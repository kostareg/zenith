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

constexpr std::uint64_t kStepLimit = 500'000'000;

std::optional<std::vector<std::uint8_t>> read_file(const char* path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) return std::nullopt;
    return std::vector<std::uint8_t>(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
}

// runs a Zelf program, printing what it sends over the UART
int run_program(zenith::emulator::Emulator& emulator, const char* path) {
    const auto program = read_file(path);
    if (!program || !emulator.load_program(*program)) {
        std::cerr << "failed to load program: " << path << '\n';
        return 1;
    }

    for (std::uint64_t steps = 0; steps < kStepLimit; ++steps) {
        const bool running = emulator.step_from_memory();
        std::cout << emulator.take_uart_output();
        if (!running) return 0;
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
    for (int i = 1; i < argc; ++i) {
        if (std::string_view(argv[i]) == "--disk" && i + 1 < argc) {
            auto image = read_file(argv[++i]);
            if (!image) {
                std::cerr << "failed to open disk image: " << argv[i] << '\n';
                return 1;
            }
            emulator->attach_disk(std::move(*image));
        } else if (program == nullptr && argv[i][0] != '-') {
            program = argv[i];
        } else {
            std::cerr << "usage: zenith-emulator-app [--disk <image>] [<program.zlf>]\n";
            return 1;
        }
    }

    if (program != nullptr) return run_program(*emulator, program);
    run_interactive(*emulator);
    return 0;
}
