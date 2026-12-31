#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <iterator>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "zenith/emulator.hpp"

namespace {

constexpr std::uint64_t kStepLimit = 2'000'000'000;
constexpr std::uint64_t kQuietSteps = 20'000'000;

std::optional<std::vector<std::uint8_t>> read_file(const char* path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) return std::nullopt;
    return std::vector<std::uint8_t>(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
}

// the USB HID usage of a key that types character without Shift, or zero
std::uint16_t key_code(char character) {
    if (character >= 'a' && character <= 'z') return static_cast<std::uint16_t>(0x04 + (character - 'a'));
    if (character >= '1' && character <= '9') return static_cast<std::uint16_t>(0x1E + (character - '1'));
    switch (character) {
    case '0':
        return 0x27;
    case '\n':
        return 0x28;
    case '\b':
        return 0x2A;
    case ' ':
        return 0x2C;
    case '-':
        return 0x2D;
    case '.':
        return 0x37;
    case '/':
        return 0x38;
    default:
        return 0;
    }
}

// runs from the current pc, typing on the keyboard and printing what is sent over the UART.
// A program waiting for keys never stops, so once the text is typed it also ends the run
// after a while without output.
int run(zenith::emulator::Emulator& emulator, std::string_view text) {
    std::size_t typed = 0;
    std::uint64_t quiet_steps = 0;

    for (std::uint64_t steps = 0; steps < kStepLimit; ++steps) {
        const bool running = emulator.step_from_memory();
        const std::string output = emulator.take_uart_output();
        std::cout << output;
        if (!running) return 0;

        quiet_steps = output.empty() ? quiet_steps + 1 : 0;
        if (text.empty() || !emulator.keyboard_idle()) continue;
        if (typed < text.size()) {
            const std::uint16_t code = key_code(text[typed++]);
            static_cast<void>(emulator.push_key_event(code, true));
            static_cast<void>(emulator.push_key_event(code, false));
            quiet_steps = 0;
        } else if (quiet_steps > kQuietSteps) {
            return 0;
        }
    }

    std::cerr << "the program did not stop\n";
    return 1;
}

// executes instructions typed as hexadecimal, then prints the registers
void run_interactive(zenith::emulator::Emulator& emulator) {
    std::cout << "Zenith emulator native build\n"
              << "Version: " << zenith::emulator::Emulator::version() << '\n';

    std::uint32_t instruction = 0;
    while (std::cout << "> 0x", std::cin >> std::hex >> instruction) {
        emulator.step(instruction);
        std::cout << std::dec;
    }

    const auto registers = emulator.get_registers();
    for (int i = 0; i < 32; ++i) {
        std::cout << "register " << i << ": " << registers[i] << std::endl;
    }
}

} // namespace

int main(int argc, char* argv[]) {
    // the framebuffer is too large for the stack
    const auto emulator = std::make_unique<zenith::emulator::Emulator>();
    emulator->reset();

    const char* program = nullptr;
    const char* rom = nullptr;
    std::string text;
    for (int i = 1; i < argc; ++i) {
        const std::string_view argument = argv[i];
        if (argument == "--disk" && i + 1 < argc) {
            auto image = read_file(argv[++i]);
            if (!image) {
                std::cerr << "failed to open disk image: " << argv[i] << '\n';
                return 1;
            }
            emulator->attach_disk(std::move(*image));
        } else if (argument == "--rom" && i + 1 < argc) {
            rom = argv[++i];
        } else if (argument == "--type" && i + 1 < argc) {
            text = argv[++i];
        } else if (program == nullptr && argv[i][0] != '-') {
            program = argv[i];
        } else {
            std::cerr << "usage: zenith-emulator-app [--disk <image>] [--type <text>] [<program.zlf> | --rom <rom.zlf>]\n";
            return 1;
        }
    }

    if (rom != nullptr) {
        const auto image = read_file(rom);
        if (program != nullptr || !image || !emulator->load_rom(*image)) {
            std::cerr << "failed to load boot ROM: " << rom << '\n';
            return 1;
        }
        emulator->reset();
        return run(*emulator, text);
    }
    if (program != nullptr) {
        const auto image = read_file(program);
        if (!image || !emulator->load_program(*image)) {
            std::cerr << "failed to load program: " << program << '\n';
            return 1;
        }
        return run(*emulator, text);
    }
    run_interactive(*emulator);
    return 0;
}
