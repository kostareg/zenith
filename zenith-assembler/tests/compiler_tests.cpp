#include "test_utils.hpp"

#include "zenith/compiler.hpp"
#include "zenith/parser.hpp"

#include <cstddef>
#include <cstdint>
#include <stdexcept>
#include <vector>

#include <gtest/gtest.h>

namespace {

using namespace zenith::assembler;

TEST(Compiler, EncodesInstructionsAndPcRelativeLabels) {
    const Ast ast = test::parse_source(R"(.main
start: add r1, r2, r3
  addi a0, zero, 42
  beq r1, r2, start
  j start
.data
  value: .byte 100
)");

    const std::vector<std::uint32_t> code = Compiler(ast).compile();

    ASSERT_EQ(code.size(), 4);

    EXPECT_EQ(code[0] & 0x7F, 0x00U);
    EXPECT_EQ(test::field1(code[0]), 1);
    EXPECT_EQ(test::field2(code[0]), 2);
    EXPECT_EQ(test::field3(code[0]), 3);

    EXPECT_EQ(code[1] & 0x7F, 0x04);
    EXPECT_EQ(test::field1(code[1]), 3);
    EXPECT_EQ(test::field2(code[1]), 0);
    EXPECT_EQ(test::imm15(code[1]), 42);

    EXPECT_EQ(code[2] & 0x7F, 0x14);
    EXPECT_EQ(test::field1(code[2]), 1);
    EXPECT_EQ(test::field2(code[2]), 2);
    EXPECT_EQ(test::imm15(code[2]), -8);

    EXPECT_EQ(code[3] & 0x7F, 0x1A);
    EXPECT_EQ(test::field1(code[3]), 0);
    EXPECT_EQ(test::imm20(code[3]), -12);
}

TEST(Compiler, EncodesTensorInstructions) {
    const Ast ast = test::parse_source(R"(.main
  tld q1, a0, 128
  tsd q31, sp, -128
  tmac q2, q3, q4
  tmov q5, q6
  tfill q7, -1
  tscale q8, q9, 101
  targmax a1, q10
  tcast q11, t0
  tsync
)");

    const std::vector<std::uint32_t> code = Compiler(ast).compile();
    ASSERT_EQ(code.size(), 9);

    const auto expect = [&code](std::size_t i, std::uint32_t opcode, std::uint32_t f1, std::uint32_t f2) {
        EXPECT_EQ(code[i] & 0x7F, opcode) << i;
        EXPECT_EQ(test::field1(code[i]), f1) << i;
        EXPECT_EQ(test::field2(code[i]), f2) << i;
    };
    expect(0, 0x12, 1, 3);
    EXPECT_EQ(test::imm15(code[0]), 128);
    expect(1, 0x13, 31, 2);
    EXPECT_EQ(test::imm15(code[1]), -128);
    expect(2, 0x23, 2, 3);
    EXPECT_EQ(test::field3(code[2]), 4);
    expect(3, 0x26, 5, 6);
    expect(4, 0x27, 7, 0);
    EXPECT_EQ(test::imm15(code[4]), -1);
    expect(5, 0x28, 8, 9);
    EXPECT_EQ(test::imm15(code[5]), 101);
    expect(6, 0x2A, 4, 10);
    expect(7, 0x2C, 11, 11);
    EXPECT_EQ(code[8], 0x2DU);
}

TEST(Compiler, RejectsWrongTensorOperands) {
    for (const char* line : {"tadd q1, q2, t0", "tmov q32, q0", "tsum q1, q2", "tld q1, q2, 0", "add q1, r2, r3",
                             "tsync q0"}) {
        const Ast ast = test::parse_source(std::string(".main\n  ") + line + "\n");
        EXPECT_THROW(static_cast<void>(Compiler(ast).compile()), std::runtime_error) << line;
    }
}

TEST(Compiler, EmitsDataDirectives) {
    const Ast ast = test::parse_source(R"(.data
bytes: .byte 1, 2, 3
word: .quad -1
gap: .zero 2
.main
  l64 t0, zero, word
)");

    const ProgramImage image = Compiler(ast).compile_program();

    ASSERT_EQ(image.data.size(), 13);
    EXPECT_EQ(image.data[0], 1);
    EXPECT_EQ(image.data[1], 2);
    EXPECT_EQ(image.data[2], 3);
    for (std::size_t i = 3; i < 11; ++i) {
        EXPECT_EQ(image.data[i], 0xFF);
    }
    EXPECT_EQ(image.data[11], 0);
    EXPECT_EQ(image.data[12], 0);

    ASSERT_EQ(image.code.size(), 1);
    EXPECT_EQ(test::imm15(image.code[0]), 3);
}

TEST(Compiler, RejectsDuplicateLabels) {
    const Ast ast = test::parse_source(R"(.main
same: add r0, r0, r0
same: add r1, r1, r1
)");

    EXPECT_THROW(static_cast<void>(Compiler(ast).compile()), std::runtime_error);
}

TEST(Compiler, EncodesBitwiseAndShiftInstructions) {
    const Ast ast = test::parse_source(R"(.main
  not r1, r2
  sll r3, r4, r5
  srl r6, r7, r8
  sla r9, r10, r11
  sra r12, r13, r14
)");

    const std::vector<std::uint32_t> code = Compiler(ast).compile();

    ASSERT_EQ(code.size(), 5);

    EXPECT_EQ(code[0] & 0x7F, 0x1CU);
    EXPECT_EQ(test::field1(code[0]), 1);
    EXPECT_EQ(test::field2(code[0]), 2);
    EXPECT_EQ(test::field3(code[0]), 0);

    EXPECT_EQ(code[1] & 0x7F, 0x1DU);
    EXPECT_EQ(test::field1(code[1]), 3);
    EXPECT_EQ(test::field2(code[1]), 4);
    EXPECT_EQ(test::field3(code[1]), 5);

    EXPECT_EQ(code[2] & 0x7F, 0x1EU);
    EXPECT_EQ(test::field1(code[2]), 6);
    EXPECT_EQ(test::field2(code[2]), 7);
    EXPECT_EQ(test::field3(code[2]), 8);

    EXPECT_EQ(code[3] & 0x7F, 0x1FU);
    EXPECT_EQ(test::field1(code[3]), 9);
    EXPECT_EQ(test::field2(code[3]), 10);
    EXPECT_EQ(test::field3(code[3]), 11);

    EXPECT_EQ(code[4] & 0x7F, 0x20U);
    EXPECT_EQ(test::field1(code[4]), 12);
    EXPECT_EQ(test::field2(code[4]), 13);
    EXPECT_EQ(test::field3(code[4]), 14);
}

} // namespace
