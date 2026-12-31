#include "zenith/emulator.hpp"

#include <bit>
#include <cstddef>
#include <cstdint>
#include <algorithm>
#include <limits>
#include <optional>
#include <utility>

namespace zenith::emulator {

namespace {

constexpr std::size_t kByteLanes = Emulator::kTensorBytes;
constexpr std::size_t kWordLanes = Emulator::kTensorBytes / 4;

// lanes are little-endian: int8 lanes are single bytes, int32 lanes are four
std::int32_t byte_lane(const Emulator::Tensor& tensor, std::size_t lane) noexcept {
    return std::bit_cast<std::int8_t>(tensor[lane]);
}

std::int32_t word_lane(const Emulator::Tensor& tensor, std::size_t lane) noexcept {
    std::uint32_t value = 0;
    for (std::size_t i = 0; i < 4; ++i) value |= static_cast<std::uint32_t>(tensor[lane * 4 + i]) << (i * 8U);
    return std::bit_cast<std::int32_t>(value);
}

void set_word_lane(Emulator::Tensor& tensor, std::size_t lane, std::uint32_t value) noexcept {
    for (std::size_t i = 0; i < 4; ++i) tensor[lane * 4 + i] = static_cast<std::uint8_t>(value >> (i * 8U));
}

std::uint8_t saturate_int8(std::int64_t value) noexcept {
    return static_cast<std::uint8_t>(std::clamp<std::int64_t>(value, -128, 127));
}

} // namespace

bool Emulator::is_memory_access_in_bounds(
    const std::array<std::uint8_t, kMemorySize>& memory, std::uint64_t address, std::size_t width
) noexcept {
    const auto memory_size = static_cast<std::uint64_t>(memory.size());

    if (address > memory_size) return false;
    if (width > memory.size()) return false;
    return address <= memory_size - width;
}

std::uint64_t Emulator::read_little_endian(
    const std::array<std::uint8_t, kMemorySize>& memory, std::uint64_t address, std::size_t width, bool& ok
) noexcept {
    ok = is_memory_access_in_bounds(memory, address, width);
    if (!ok) return 0;

    std::uint64_t value = 0;
    const auto start = static_cast<std::size_t>(address);
    for (std::size_t i = 0; i < width; ++i) {
        value |= static_cast<std::uint64_t>(memory[start + i]) << (i * 8U);
    }
    return value;
}

bool Emulator::write_little_endian(
    std::array<std::uint8_t, kMemorySize>& memory, std::uint64_t address, std::size_t width, std::uint64_t value
) noexcept {
    if (!is_memory_access_in_bounds(memory, address, width)) return false;

    const auto start = static_cast<std::size_t>(address);
    for (std::size_t i = 0; i < width; ++i) {
        memory[start + i] = static_cast<std::uint8_t>((value >> (i * 8U)) & 0xFFU);
    }
    return true;
}

std::uint64_t Emulator::signed_divide(std::uint64_t lhs_bits, std::uint64_t rhs_bits, bool& ok) noexcept {
    const auto lhs = std::bit_cast<std::int64_t>(lhs_bits);
    const auto rhs = std::bit_cast<std::int64_t>(rhs_bits);
    ok = rhs != 0;

    if (rhs == 0) return 0;
    if (lhs == std::numeric_limits<std::int64_t>::min() && rhs == -1) return lhs_bits;

    return std::bit_cast<std::uint64_t>(lhs / rhs);
}

bool Emulator::read_keyboard_register(std::uint64_t address, std::size_t width, std::uint64_t& value) noexcept {
    const auto read_register =
        [address, width](std::uint64_t register_address, std::uint32_t register_value, std::uint64_t& output) noexcept {
            if (address < register_address) return false;

            const auto offset = address - register_address;
            if (offset > 4 || width > 4 || offset > 4 - width) return false;

            output = (static_cast<std::uint64_t>(register_value) >> (offset * 8U)) & ((1ULL << (width * 8U)) - 1ULL);
            return true;
        };

    if (read_register(kKeyboardStatusControlAddress, keyboard_status(), value)) return true;
    if (address >= kKeyboardKeyEventAddress && address < kKeyboardKeyEventAddress + 4) {
        return read_register(kKeyboardKeyEventAddress, pop_key_event(), value);
    }
    return read_register(kKeyboardFifoCountAddress, static_cast<std::uint32_t>(keyboard_fifo_count), value);
}

bool Emulator::write_keyboard_register(std::uint64_t address, std::size_t width, std::uint64_t value) noexcept {
    if (address > kKeyboardStatusControlAddress || width == 0) return false;

    const auto last_byte = address + width - 1;
    if (last_byte < kKeyboardStatusControlAddress || last_byte >= kKeyboardStatusControlAddress + 4) return false;

    const auto register_byte_offset = kKeyboardStatusControlAddress - address;
    const auto control_byte = static_cast<std::uint8_t>((value >> (register_byte_offset * 8U)) & 0xFFU);

    keyboard_enabled = (control_byte & kKeyboardEnableBit) != 0;
    if ((control_byte & kKeyboardOverflowBit) != 0) keyboard_overflow = false;
    if ((control_byte & kKeyboardClearFifoBit) != 0) {
        keyboard_fifo_head = 0;
        keyboard_fifo_count = 0;
    }

    return true;
}

std::uint32_t Emulator::keyboard_status() const noexcept {
    std::uint32_t status = 0;
    if (keyboard_fifo_count > 0) status |= kKeyboardReadyBit;
    if (keyboard_fifo_count == keyboard_fifo.size()) status |= kKeyboardFullBit;
    if (keyboard_overflow) status |= kKeyboardOverflowBit;
    if (keyboard_enabled) status |= kKeyboardEnableBit;
    return status;
}

std::uint32_t Emulator::pop_key_event() noexcept {
    if (keyboard_fifo_count == 0) return 0;

    const auto event = keyboard_fifo[keyboard_fifo_head];
    keyboard_fifo_head = (keyboard_fifo_head + 1) % keyboard_fifo.size();
    --keyboard_fifo_count;
    return event;
}

bool Emulator::read_memory(std::uint64_t address, std::size_t width, std::uint64_t& value) noexcept {
    bool ok = false;
    value = read_little_endian(memory, address, width, ok);
    if (ok) return true;

    if (read_rom(address, width, value)) return true;

    if (read_keyboard_register(address, width, value)) return true;
    if (read_device_register(address, width, value)) return true;

    if (address >= kFramebufferPixelBase) {
        const auto offset = address - kFramebufferPixelBase;
        if (width > framebuffer.size() || offset > framebuffer.size() - width) return false;

        value = 0;
        const auto start = static_cast<std::size_t>(offset);
        for (std::size_t i = 0; i < width; ++i) {
            value |= static_cast<std::uint64_t>(framebuffer[start + i]) << (i * 8U);
        }
        return true;
    }

    const auto read_framebuffer_register =
        [address, width](std::uint64_t register_address, std::uint32_t register_value, std::uint64_t& output) noexcept {
            if (address < register_address) return false;

            const auto offset = address - register_address;
            if (offset > 4 || width > 4 || offset > 4 - width) return false;

            output = (static_cast<std::uint64_t>(register_value) >> (offset * 8U)) & ((1ULL << (width * 8U)) - 1ULL);
            return true;
        };

    const auto resolution =
        static_cast<std::uint32_t>(kFramebufferWidth) | (static_cast<std::uint32_t>(kFramebufferHeight) << 16U);
    if (read_framebuffer_register(kFramebufferResolutionAddress, resolution, value)) return true;

    const auto status = framebuffer_enabled ? kFramebufferEnableBit : 0U;
    return read_framebuffer_register(kFramebufferStatusControlAddress, status, value);
}

bool Emulator::write_memory(std::uint64_t address, std::size_t width, std::uint64_t value) {
    if (write_little_endian(memory, address, width, value)) return true;

    if (write_keyboard_register(address, width, value)) return true;
    if (write_device_register(address, width, value)) return true;

    if (address >= kFramebufferPixelBase) {
        const auto offset = address - kFramebufferPixelBase;
        if (width > framebuffer.size() || offset > framebuffer.size() - width) return false;

        const auto start = static_cast<std::size_t>(offset);
        for (std::size_t i = 0; i < width; ++i) {
            framebuffer[start + i] = static_cast<std::uint8_t>((value >> (i * 8U)) & 0xFFU);
        }
        return true;
    }

    if (address <= kFramebufferStatusControlAddress && width <= 8) {
        const auto last_byte = address + width - 1;
        if (last_byte >= kFramebufferStatusControlAddress && last_byte < kFramebufferStatusControlAddress + 4) {
            const auto register_byte_offset = kFramebufferStatusControlAddress - address;
            const auto control_byte = static_cast<std::uint8_t>((value >> (register_byte_offset * 8U)) & 0xFFU);
            framebuffer_enabled = (control_byte & kFramebufferEnableBit) != 0;
            return true;
        }
    }

    return false;
}

void Emulator::reset() {
    pc = rom.empty() ? 0 : kRomBase;
    registers.fill(0);
    tensor_registers.fill({});
    memory.fill(0);
    framebuffer.fill(0);
    keyboard_fifo.fill(0);
    keyboard_fifo_head = 0;
    keyboard_fifo_count = 0;
    framebuffer_enabled = false;
    keyboard_enabled = false;
    keyboard_overflow = false;
    disk_buffer.fill(0);
    disk_sector = 0;
    disk_error = false;
    uart_output.clear();
}

// the UART transmitter and the block device; reads finish at once, so BUSY is never set
bool Emulator::read_device_register(std::uint64_t address, std::size_t width, std::uint64_t& value) noexcept {
    if (address >= kDiskBufferAddress && address - kDiskBufferAddress < kSectorSize) {
        const auto offset = static_cast<std::size_t>(address - kDiskBufferAddress);
        if (width > kSectorSize - offset) return false;

        value = 0;
        for (std::size_t i = 0; i < width; ++i) {
            value |= static_cast<std::uint64_t>(disk_buffer[offset + i]) << (i * 8U);
        }
        return true;
    }

    if (width != 4) return false;

    if (address == kUartStatusAddress) {
        value = kUartTxReadyBit;
    } else if (address == kDiskSectorAddress) {
        value = disk_sector;
    } else if (address == kDiskStatusAddress) {
        value = (disk_error ? kDiskErrorBit : 0U) | (disk.empty() ? 0U : kDiskPresentBit);
    } else {
        return false;
    }
    return true;
}

bool Emulator::write_device_register(std::uint64_t address, std::size_t width, std::uint64_t value) {
    if (address == kUartTxDataAddress) {
        uart_output.push_back(static_cast<char>(value & 0xFFU));
        return true;
    }

    if (width != 4) return false;

    if (address == kDiskSectorAddress) {
        disk_sector = static_cast<std::uint32_t>(value);
        return true;
    }
    if (address == kDiskCommandAddress) {
        if (static_cast<std::uint32_t>(value) == kDiskReadCommand) read_sector();
        return true;
    }
    return false;
}

void Emulator::read_sector() noexcept {
    disk_error = disk_sector >= disk.size() / kSectorSize;
    if (disk_error) return;

    const auto start = static_cast<std::size_t>(disk_sector) * kSectorSize;
    std::copy_n(disk.begin() + static_cast<std::ptrdiff_t>(start), kSectorSize, disk_buffer.begin());
}

void Emulator::attach_disk(std::vector<std::uint8_t> image) noexcept {
    disk = std::move(image);
}

std::string Emulator::take_uart_output() {
    return std::exchange(uart_output, {});
}

namespace {

constexpr std::size_t kZelfHeaderSize = 40;

struct ZelfSections {
    std::uint64_t data_size;
    std::uint64_t code_size;
    std::uint64_t entry_offset;
};

// the header of a Zelf file, if it is valid and the file holds both sections
std::optional<ZelfSections> parse_zelf(const std::vector<std::uint8_t>& zelf) noexcept {
    if (zelf.size() < kZelfHeaderSize || zelf[0] != 'Z' || zelf[1] != 'E' || zelf[2] != 'L' || zelf[3] != 'F') {
        return std::nullopt;
    }

    // name length, then three reserved bytes, then the zero-padded name
    const std::size_t name_length = zelf[4];
    if (name_length > 8 || zelf[5] != 0 || zelf[6] != 0 || zelf[7] != 0) return std::nullopt;
    for (std::size_t i = name_length; i < 8; ++i) {
        if (zelf[8 + i] != 0) return std::nullopt;
    }

    const auto read_quad = [&zelf](std::size_t offset) noexcept {
        std::uint64_t value = 0;
        for (std::size_t i = 0; i < 8; ++i) {
            value |= static_cast<std::uint64_t>(zelf[offset + i]) << (i * 8U);
        }
        return value;
    };
    const ZelfSections sections{read_quad(16), read_quad(24), read_quad(32)};

    const auto body_size = zelf.size() - kZelfHeaderSize;
    if (sections.data_size > body_size || sections.code_size > body_size - sections.data_size) return std::nullopt;
    if (sections.code_size % 4 != 0 || sections.entry_offset % 4 != 0) return std::nullopt;
    if (sections.entry_offset >= sections.code_size) return std::nullopt;
    return sections;
}

} // namespace

bool Emulator::load_program(const std::vector<std::uint8_t>& zelf) noexcept {
    const auto sections = parse_zelf(zelf);
    if (!sections) return false;
    if (sections->data_size > kInitialStackPointer || sections->code_size > kMemorySize - kCodeBase) return false;

    const auto data = zelf.begin() + static_cast<std::ptrdiff_t>(kZelfHeaderSize);
    const auto code = data + static_cast<std::ptrdiff_t>(sections->data_size);
    std::copy(data, code, memory.begin());
    std::copy(code, code + static_cast<std::ptrdiff_t>(sections->code_size), memory.begin() + kCodeBase);
    pc = kCodeBase + sections->entry_offset;
    return true;
}

bool Emulator::load_rom(const std::vector<std::uint8_t>& zelf) noexcept {
    const auto sections = parse_zelf(zelf);
    // the ROM starts at its first instruction and has no data section
    if (!sections || sections->data_size != 0 || sections->entry_offset != 0 || sections->code_size > kRomSize) {
        return false;
    }

    rom.assign(kRomSize, 0);
    const auto code = zelf.begin() + static_cast<std::ptrdiff_t>(kZelfHeaderSize);
    std::copy(code, code + static_cast<std::ptrdiff_t>(sections->code_size), rom.begin());
    return true;
}

void Emulator::unload_rom() noexcept {
    rom.clear();
}

bool Emulator::read_rom(std::uint64_t address, std::size_t width, std::uint64_t& value) const noexcept {
    if (address < kRomBase || rom.empty()) return false;

    const auto offset = address - kRomBase;
    if (width > rom.size() || offset > rom.size() - width) return false;

    value = 0;
    for (std::size_t i = 0; i < width; ++i) {
        value |= static_cast<std::uint64_t>(rom[static_cast<std::size_t>(offset) + i]) << (i * 8U);
    }
    return true;
}

bool Emulator::step_from_memory() {
    bool ok = false;
    std::uint64_t fetched = read_little_endian(memory, pc, 4, ok);
    if (!ok && !read_rom(pc, 4, fetched)) return false;

    const auto previous_pc = pc;
    step(static_cast<std::uint32_t>(fetched));
    return pc != previous_pc;
}

bool Emulator::run(std::uint32_t steps) {
    for (std::uint32_t i = 0; i < steps; ++i) {
        if (!step_from_memory()) return false;
    }
    return true;
}

bool Emulator::keyboard_idle() const noexcept {
    return keyboard_enabled && keyboard_fifo_count == 0;
}

bool Emulator::load_data(const std::vector<std::uint8_t>& data) noexcept {
    if (data.size() > kInitialStackPointer || data.size() > memory.size()) {
        return false;
    }

    std::copy(data.begin(), data.end(), memory.begin());
    return true;
}

bool Emulator::push_key_event(std::uint16_t key_code, bool pressed, bool repeat) noexcept {
    if (!keyboard_enabled) return false;

    if (keyboard_fifo_count == keyboard_fifo.size()) {
        keyboard_overflow = true;
        return false;
    }

    auto event = static_cast<std::uint32_t>(key_code);
    if (pressed) event |= kKeyboardPressedBit;
    if (repeat) event |= kKeyboardRepeatBit;

    const auto tail = (keyboard_fifo_head + keyboard_fifo_count) % keyboard_fifo.size();
    keyboard_fifo[tail] = event;
    ++keyboard_fifo_count;
    return true;
}

bool Emulator::push_ps2_scan_code(std::uint8_t scan_code) noexcept {
    static_cast<void>(scan_code);
    return push_key_event(kKeyboardHardwarePlaceholderKeyCode, true, false);
}

void Emulator::step(std::uint32_t instruction) {
    const auto read_register_bits = [this](std::uint32_t index) noexcept {
        return std::bit_cast<std::uint64_t>(registers[index]);
    };
    const auto read_register_signed = [this](std::uint32_t index) noexcept { return registers[index]; };
    const auto write_register_bits = [this](std::uint32_t index, std::uint64_t value) noexcept {
        if (index == 0) return;

        registers[index] = std::bit_cast<std::int64_t>(value);
    };
    const auto write_register_signed = [&write_register_bits](std::uint32_t index, std::int64_t value) noexcept {
        write_register_bits(index, std::bit_cast<std::uint64_t>(value));
    };
    const auto load_signed = [this, &write_register_bits, &write_register_signed](
                                 std::uint32_t rd, std::uint64_t address, std::size_t width
                             ) noexcept {
        bool ok = false;
        std::uint64_t value = 0;
        ok = read_memory(address, width, value);
        if (!ok) return;

        switch (width) {
        case 1:
            write_register_signed(rd, static_cast<std::int8_t>(value));
            break;
        case 2:
            write_register_signed(rd, static_cast<std::int16_t>(value));
            break;
        case 4:
            write_register_signed(rd, static_cast<std::int32_t>(value));
            break;
        case 8:
            write_register_bits(rd, value);
            break;
        default:
            break;
        }
    };

    const auto op = static_cast<Operator>(instruction & 0x7FU);
    std::uint64_t next_pc = pc + 4;

    switch (op) {
    case Operator::Add: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) + read_register_bits(rs2));
        break;
    }
    case Operator::Sub: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) - read_register_bits(rs2));
        break;
    }
    case Operator::Mul: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) * read_register_bits(rs2));
        break;
    }
    case Operator::Div: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        bool ok = false;
        const auto quotient = signed_divide(read_register_bits(rs1), read_register_bits(rs2), ok);
        if (ok) write_register_bits(rd, quotient);
        break;
    }
    case Operator::Addi: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto imm = decode_imm_15(instruction);
        write_register_bits(rd, read_register_bits(rs1) + static_cast<std::uint64_t>(imm));
        break;
    }
    case Operator::Muli: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto imm = decode_imm_15(instruction);
        write_register_bits(rd, read_register_bits(rs1) * static_cast<std::uint64_t>(imm));
        break;
    }
    case Operator::Divi: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto imm = decode_imm_15(instruction);
        bool ok = false;
        const auto quotient =
            signed_divide(read_register_bits(rs1), std::bit_cast<std::uint64_t>(static_cast<std::int64_t>(imm)), ok);
        if (ok) write_register_bits(rd, quotient);
        break;
    }
    case Operator::BitAnd: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) & read_register_bits(rs2));
        break;
    }
    case Operator::BitOr: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) | read_register_bits(rs2));
        break;
    }
    case Operator::BitXor: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        write_register_bits(rd, read_register_bits(rs1) ^ read_register_bits(rs2));
        break;
    }
    case Operator::BitNot: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        write_register_bits(rd, ~read_register_bits(rs1));
        break;
    }
    case Operator::ShiftLeftLogical:
    case Operator::ShiftLeftArithmetic: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        const auto amount = read_register_bits(rs2) & 0x3FU;
        write_register_bits(rd, read_register_bits(rs1) << amount);
        break;
    }
    case Operator::ShiftRightLogical: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        const auto amount = read_register_bits(rs2) & 0x3FU;
        write_register_bits(rd, read_register_bits(rs1) >> amount);
        break;
    }
    case Operator::ShiftRightArithmetic: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        const auto rs2 = decode_field_3(instruction);
        const auto amount = read_register_bits(rs2) & 0x3FU;
        write_register_signed(rd, read_register_signed(rs1) >> amount);
        break;
    }
    case Operator::L8: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        load_signed(rd, add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 1);
        break;
    }
    case Operator::L16: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        load_signed(rd, add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 2);
        break;
    }
    case Operator::L32: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        load_signed(rd, add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 4);
        break;
    }
    case Operator::L64: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        load_signed(rd, add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 8);
        break;
    }
    case Operator::S8: {
        const auto rs2 = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        static_cast<void>(
            write_memory(add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 1, read_register_bits(rs2))
        );
        break;
    }
    case Operator::S16: {
        const auto rs2 = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        static_cast<void>(
            write_memory(add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 2, read_register_bits(rs2))
        );
        break;
    }
    case Operator::S32: {
        const auto rs2 = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        static_cast<void>(
            write_memory(add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 4, read_register_bits(rs2))
        );
        break;
    }
    case Operator::S64: {
        const auto rs2 = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        static_cast<void>(
            write_memory(add_offset(read_register_bits(rs1), decode_imm_15(instruction)), 8, read_register_bits(rs2))
        );
        break;
    }
    case Operator::Beq: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) == read_register_signed(rs2))
            next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Bne: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) != read_register_signed(rs2))
            next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Bge: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) >= read_register_signed(rs2))
            next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Ble: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) <= read_register_signed(rs2))
            next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Bgt: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) > read_register_signed(rs2)) next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Blt: {
        const auto rs1 = decode_field_1(instruction);
        const auto rs2 = decode_field_2(instruction);
        if (read_register_signed(rs1) < read_register_signed(rs2)) next_pc = add_offset(pc, decode_imm_15(instruction));
        break;
    }
    case Operator::Jal: {
        const auto rd = decode_field_1(instruction);
        write_register_bits(rd, next_pc);
        next_pc = add_offset(pc, decode_imm_20(instruction));
        break;
    }
    case Operator::Jalr: {
        const auto rd = decode_field_1(instruction);
        const auto rs1 = decode_field_2(instruction);
        write_register_bits(rd, next_pc);
        next_pc = add_offset(read_register_bits(rs1), decode_imm_15(instruction));
        break;
    }
    case Operator::TensorLoad:
    case Operator::TensorStore:
    case Operator::TensorMatmul:
    case Operator::TensorMul:
    case Operator::TensorMac:
    case Operator::TensorAdd:
    case Operator::TensorSub:
    case Operator::TensorMove:
    case Operator::TensorFill:
    case Operator::TensorScale:
    case Operator::TensorMax:
    case Operator::TensorArgmax:
    case Operator::TensorSum:
    case Operator::TensorCast:
    case Operator::TensorSync:
        step_tensor(instruction);
        break;
    default:
        // todo: system
        break;
    }

    pc = next_pc;
    registers[0] = 0;
}

void Emulator::step_tensor(std::uint32_t instruction) {
    const auto field1 = decode_field_1(instruction);
    const auto field2 = decode_field_2(instruction);
    const auto field3 = decode_field_3(instruction);
    const auto immediate = decode_imm_15(instruction);
    const auto opcode = static_cast<Operator>(instruction & 0x7FU);

    // results are built in a copy, since the destination may also be a source
    const Tensor a = tensor_registers[field2];
    const Tensor b = tensor_registers[field3];
    Tensor result = tensor_registers[field1];

    const auto write_tensor = [this, field1, &result] { tensor_registers[field1] = result; };
    const auto write_scalar = [this, field1](std::int64_t value) {
        if (field1 != 0) registers[field1] = value;
    };

    switch (opcode) {
    case Operator::TensorLoad: {
        const auto address = add_offset(std::bit_cast<std::uint64_t>(registers[field2]), immediate);
        for (std::size_t offset = 0; offset < kTensorBytes; offset += 8) {
            std::uint64_t value = 0;
            // like a scalar load, a failed one leaves the destination unchanged
            if (!read_memory(address + offset, 8, value)) return;
            for (std::size_t i = 0; i < 8; ++i) result[offset + i] = static_cast<std::uint8_t>(value >> (i * 8U));
        }
        write_tensor();
        break;
    }
    case Operator::TensorStore: {
        const auto address = add_offset(std::bit_cast<std::uint64_t>(registers[field2]), immediate);
        for (std::size_t offset = 0; offset < kTensorBytes; offset += 8) {
            std::uint64_t value = 0;
            for (std::size_t i = 0; i < 8; ++i) {
                value |= static_cast<std::uint64_t>(tensor_registers[field1][offset + i]) << (i * 8U);
            }
            if (!write_memory(address + offset, 8, value)) return;
        }
        break;
    }
    case Operator::TensorMatmul:
        // 8x4 int32 = 8x16 int8 times 16x4 int8, all row-major
        for (std::size_t row = 0; row < 8; ++row) {
            for (std::size_t column = 0; column < 4; ++column) {
                std::int32_t sum = 0;
                for (std::size_t k = 0; k < 16; ++k) sum += byte_lane(a, row * 16 + k) * byte_lane(b, k * 4 + column);
                set_word_lane(result, row * 4 + column, static_cast<std::uint32_t>(sum));
            }
        }
        write_tensor();
        break;
    case Operator::TensorMul:
        for (std::size_t i = 0; i < kByteLanes; ++i) result[i] = saturate_int8(byte_lane(a, i) * byte_lane(b, i));
        write_tensor();
        break;
    case Operator::TensorAdd:
        for (std::size_t i = 0; i < kByteLanes; ++i) result[i] = saturate_int8(byte_lane(a, i) + byte_lane(b, i));
        write_tensor();
        break;
    case Operator::TensorSub:
        for (std::size_t i = 0; i < kByteLanes; ++i) result[i] = saturate_int8(byte_lane(a, i) - byte_lane(b, i));
        write_tensor();
        break;
    case Operator::TensorMac:
        for (std::size_t i = 0; i < kWordLanes; ++i) {
            std::int32_t dot = 0;
            for (std::size_t k = 0; k < 4; ++k) dot += byte_lane(a, i * 4 + k) * byte_lane(b, i * 4 + k);
            // the accumulator wraps
            const auto accumulator = static_cast<std::uint32_t>(word_lane(result, i));
            set_word_lane(result, i, accumulator + static_cast<std::uint32_t>(dot));
        }
        write_tensor();
        break;
    case Operator::TensorMove:
        result = a;
        write_tensor();
        break;
    case Operator::TensorFill:
        result.fill(static_cast<std::uint8_t>(immediate));
        write_tensor();
        break;
    case Operator::TensorScale: {
        const auto shift = static_cast<unsigned>(immediate) & 0x1FU;
        const auto first = ((static_cast<unsigned>(immediate) >> 5U) & 0x3U) * kWordLanes;
        const std::int64_t half = shift == 0 ? 0 : std::int64_t{1} << (shift - 1U);
        for (std::size_t i = 0; i < kWordLanes; ++i) {
            result[first + i] = saturate_int8((word_lane(a, i) + half) >> shift);
        }
        write_tensor();
        break;
    }
    case Operator::TensorMax:
    case Operator::TensorArgmax: {
        std::size_t best = 0;
        for (std::size_t i = 1; i < kWordLanes; ++i) {
            if (word_lane(a, i) > word_lane(a, best)) best = i;
        }
        write_scalar(opcode == Operator::TensorMax ? word_lane(a, best) : static_cast<std::int64_t>(best));
        break;
    }
    case Operator::TensorSum: {
        std::int64_t sum = 0;
        for (std::size_t i = 0; i < kWordLanes; ++i) sum += word_lane(a, i);
        write_scalar(sum);
        break;
    }
    case Operator::TensorCast: {
        const auto value = static_cast<std::uint32_t>(std::bit_cast<std::uint64_t>(registers[field2]));
        for (std::size_t i = 0; i < kWordLanes; ++i) set_word_lane(result, i, value);
        write_tensor();
        break;
    }
    default:
        // tsync: instructions finish in order, so there is nothing to wait for
        break;
    }
}

const Emulator::Tensor& Emulator::get_tensor_register(std::size_t index) const noexcept {
    return tensor_registers[index % tensor_registers.size()];
}

std::uint8_t Emulator::peek(std::uint64_t address) const noexcept {
    return address < memory.size() ? memory[static_cast<std::size_t>(address)] : 0;
}

std::string_view Emulator::version() noexcept {
    return "0.1.0";
}

std::array<int64_t, 32> Emulator::get_registers() {
    return registers;
}

const std::array<std::uint8_t, Emulator::kFramebufferSize>& Emulator::get_framebuffer() const noexcept {
    return framebuffer;
}

} // namespace zenith::emulator

#ifdef __EMSCRIPTEN__

#include <emscripten/bind.h>
#include <emscripten/val.h>

#include <string>

emscripten::val get_registers(zenith::emulator::Emulator& emulator) {
    const auto registers = emulator.get_registers();
    auto result = emscripten::val::array();
    const auto big_int = emscripten::val::global("BigInt");

    for (std::size_t i = 0; i < registers.size(); ++i) {
        result.set(i, big_int(std::to_string(registers[i])));
    }

    return result;
}

emscripten::val get_framebuffer(zenith::emulator::Emulator& emulator) {
    const auto& framebuffer = emulator.get_framebuffer();
    return emscripten::val(emscripten::typed_memory_view(framebuffer.size(), framebuffer.data()));
}

// copies a Uint8Array or an array of numbers
std::vector<std::uint8_t> to_bytes(emscripten::val input) {
    return emscripten::convertJSArrayToNumberVector<std::uint8_t>(input);
}

bool load_data(zenith::emulator::Emulator& emulator, emscripten::val input) {
    return emulator.load_data(to_bytes(input));
}

bool load_rom(zenith::emulator::Emulator& emulator, emscripten::val input) {
    return emulator.load_rom(to_bytes(input));
}

void attach_disk(zenith::emulator::Emulator& emulator, emscripten::val input) {
    emulator.attach_disk(to_bytes(input));
}

std::string version() {
    return std::string(zenith::emulator::Emulator::version());
}

EMSCRIPTEN_BINDINGS(zenith_emulator) {
    emscripten::class_<zenith::emulator::Emulator>("Emulator")
        .constructor<>()
        .function("reset", &zenith::emulator::Emulator::reset)
        .function("loadData", &load_data)
        .function("loadRom", &load_rom)
        .function("unloadRom", &zenith::emulator::Emulator::unload_rom)
        .function("attachDisk", &attach_disk)
        .function("run", &zenith::emulator::Emulator::run)
        .function("takeUartOutput", &zenith::emulator::Emulator::take_uart_output)
        .function("pushKeyEvent", &zenith::emulator::Emulator::push_key_event)
        .function("pushPs2ScanCode", &zenith::emulator::Emulator::push_ps2_scan_code)
        .function("step", &zenith::emulator::Emulator::step)
        .function("getRegisters", &get_registers)
        .function("getFramebuffer", &get_framebuffer)
        .class_function("version", &version);
}

#endif // __EMSCRIPTEN__
