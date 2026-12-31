#include "zenith/compiler.hpp"
#include "zenith/emulator.hpp"
#include "zenith/format.hpp"
#include "zenith/lexer.hpp"
#include "zenith/parser.hpp"

#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

#include <gtest/gtest.h>

namespace {

using zenith::emulator::Emulator;

// the program and its expected output are shared with zenith-hardware/tests/tensor_tb.sv
const std::string kPrograms = ZENITH_HARDWARE_PROGRAMS;

std::unique_ptr<Emulator> run(const std::string& source) {
    using namespace zenith::assembler;

    Lexer lexer(std::vector<unsigned char>(source.begin(), source.end()));
    Parser parser(lexer.lex());
    Compiler compiler(parser.parse());

    // the emulator holds its memory and framebuffer inline, too much for the stack
    auto emulator = std::make_unique<Emulator>();
    emulator->reset();
    EXPECT_TRUE(emulator->load_program(Format("tensor", compiler.compile_program()).format()));
    EXPECT_FALSE(emulator->run(10'000)) << "the program should end in a jump to itself";
    return emulator;
}

TEST(Tensor, MatchesTheSharedProgram) {
    std::ifstream source_file(kPrograms + "/tensor.zasm");
    ASSERT_TRUE(source_file);
    const std::string source(std::istreambuf_iterator<char>(source_file), {});

    std::ifstream expected_file(kPrograms + "/tensor.expected.hex");
    ASSERT_TRUE(expected_file);
    std::vector<unsigned> expected;
    for (unsigned byte = 0; expected_file >> std::hex >> byte;) expected.push_back(byte);
    ASSERT_EQ(expected.size(), 1664U);

    const auto emulator = run(source);
    for (std::size_t i = 0; i < expected.size(); ++i) {
        ASSERT_EQ(emulator->peek(4096 + i), expected[i]) << "result byte " << i;
    }
}

TEST(Tensor, FailedLoadKeepsTheRegisterAndZeroRegisterStaysZero) {
    const auto emulator = run(R"(.main
  tfill q1, 7
  addi t0, zero, 1
  muli t0, t0, 1024
  muli t0, t0, 1024
  tld q1, t0, 0
  tsum zero, q1
end: j end
)");

    const auto& q1 = emulator->get_tensor_register(1);
    EXPECT_TRUE(std::all_of(q1.begin(), q1.end(), [](std::uint8_t byte) { return byte == 7; }));
    EXPECT_EQ(emulator->get_registers()[0], 0);
}

TEST(Tensor, ResetClearsTensorRegisters) {
    const auto emulator = run(".main\n  tfill q3, 1\nend: j end\n");
    emulator->reset();

    const auto& q3 = emulator->get_tensor_register(3);
    EXPECT_TRUE(std::all_of(q3.begin(), q3.end(), [](std::uint8_t byte) { return byte == 0; }));
}

} // namespace
