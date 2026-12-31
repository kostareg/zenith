`timescale 1ns / 1ps

import bus_pkg::*;
import zenith_instructions::*;

// the tensor instructions through the whole processor: the program shared with the
// emulator, then random operations checked against a model of the registers
module tensor_tb;

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    int failures = 0;
    int next_address = 0;

    localparam logic [63:0] RESET_PC = 64'h2000;
    localparam int BYTES = 32768;
    cpu #(.RESET_PC(RESET_PC)) dut (.*);
    random_latency_mem #(.BYTES(BYTES)) mem (.clock, .bus_req, .bus_rsp);

    task automatic emit(input logic [31:0] instruction);
        for (int i = 0; i < 4; i++)
            mem.bytes[next_address + i] = instruction[8*i +: 8];
        next_address += 4;
    endtask

    task automatic r_type(input logic [6:0] opcode, input int field1, input int field2, input int field3);
        emit({10'd0, 5'(field3), 5'(field2), 5'(field1), opcode});
    endtask

    task automatic i_type(input logic [6:0] opcode, input int field1, input int field2, input int imm);
        emit({15'(imm), 5'(field2), 5'(field1), opcode});
    endtask

    // runs from RESET_PC until the byte at marker becomes 1
    task automatic run(input int marker);
        int cycles = 0;
        reset = 1'b1;
        repeat (4) @(negedge clock);
        reset = 1'b0;
        while (mem.bytes[marker] !== 8'd1) begin
            @(negedge clock);
            if (++cycles > 1_000_000) $fatal(1, "timed out");
        end
    endtask

    task automatic clear_memory();
        for (int i = 0; i < BYTES; i++)
            mem.bytes[i] = 8'd0;
    endtask

    // ---- the shared program ----
    task automatic shared_program();
        logic [7:0] zelf [0:8191];
        logic [7:0] expected [0:1663];
        int file, size, data_size, code_size;

        clear_memory();
        file = $fopen("build/programs/tensor.zlf", "rb");
        if (file == 0) $fatal(1, "cannot open build/programs/tensor.zlf");
        size = $fread(zelf, file);
        $fclose(file);
        data_size = 0;
        code_size = 0;
        for (int i = 3; i >= 0; i--) begin
            data_size = data_size * 256 + int'(zelf[16 + i]);
            code_size = code_size * 256 + int'(zelf[24 + i]);
        end
        if (size != 40 + data_size + code_size) $fatal(1, "unexpected Zelf layout");
        for (int i = 0; i < data_size; i++) mem.bytes[i] = zelf[40 + i];
        for (int i = 0; i < code_size; i++) mem.bytes[int'(RESET_PC) + i] = zelf[40 + data_size + i];

        $readmemh("tests/programs/tensor.expected.hex", expected);
        run(4096 + 1408);
        for (int i = 0; i < 1664; i++)
            if (mem.bytes[4096 + i] !== expected[i]) begin
                if (failures < 10)
                    $error("shared program: result byte %0d expected=0x%02h actual=0x%02h",
                        i, expected[i], mem.bytes[4096 + i]);
                failures++;
            end
    endtask

    // ---- random operations ----
    localparam int REGISTERS = 6;       // few, so that operands often alias
    localparam int OPERATIONS = 600;
    localparam int DATA = 'h400, OUT = 'h1000, SCALARS = 'h1800, DONE = 'h3000;

    typedef logic [1023:0] tensor_t;
    tensor_t model [REGISTERS];
    longint scalars [OPERATIONS];
    int scalar_count;

    function automatic int byte_lane(input tensor_t t, input int i);
        return int'($signed(t[8*i +: 8]));
    endfunction

    function automatic int word_lane(input tensor_t t, input int i);
        return int'(t[32*i +: 32]);
    endfunction

    function automatic logic [7:0] saturate(input longint x);
        return x > 127 ? 8'h7F : x < -128 ? 8'h80 : 8'(x);
    endfunction

    task automatic random_operation();
        int rd, ra, rb, imm, kind, shift, best;
        longint sum;
        tensor_t a, b, d;

        rd = $urandom_range(0, REGISTERS - 1);
        ra = $urandom_range(0, REGISTERS - 1);
        rb = $urandom_range(0, REGISTERS - 1);
        kind = $urandom_range(0, 12);
        a = model[ra];
        b = model[rb];
        d = model[rd];
        case (kind)
            0: begin
                r_type(INSTR_TMATMUL, rd, ra, rb);
                for (int row = 0; row < 8; row++)
                    for (int column = 0; column < 4; column++) begin
                        int total = 0;
                        for (int k = 0; k < 16; k++)
                            total += byte_lane(a, row * 16 + k) * byte_lane(b, k * 4 + column);
                        d[32*(row * 4 + column) +: 32] = total;
                    end
            end
            1: begin
                r_type(INSTR_TMUL, rd, ra, rb);
                for (int i = 0; i < 128; i++) d[8*i +: 8] = saturate(64'(byte_lane(a, i) * byte_lane(b, i)));
            end
            2: begin
                r_type(INSTR_TMAC, rd, ra, rb);
                for (int i = 0; i < 32; i++) begin
                    int total = word_lane(d, i);
                    for (int k = 0; k < 4; k++) total += byte_lane(a, 4*i + k) * byte_lane(b, 4*i + k);
                    d[32*i +: 32] = total;
                end
            end
            3: begin
                r_type(INSTR_TADD, rd, ra, rb);
                for (int i = 0; i < 128; i++) d[8*i +: 8] = saturate(64'(byte_lane(a, i) + byte_lane(b, i)));
            end
            4: begin
                r_type(INSTR_TSUB, rd, ra, rb);
                for (int i = 0; i < 128; i++) d[8*i +: 8] = saturate(64'(byte_lane(a, i) - byte_lane(b, i)));
            end
            5: begin
                r_type(INSTR_TMOV, rd, ra, 0);
                d = a;
            end
            6: begin
                imm = $urandom_range(0, 255);
                i_type(INSTR_TFILL, rd, 0, imm);
                d = {128{8'(imm)}};
            end
            7: begin
                shift = $urandom_range(0, 31);
                imm = shift + 32 * $urandom_range(0, 3);
                i_type(INSTR_TSCALE, rd, ra, imm);
                for (int i = 0; i < 32; i++) begin
                    longint x = longint'(word_lane(a, i));
                    if (shift > 0) x = (x + (64'sd1 << (shift - 1))) >>> shift;
                    d[8*((imm / 32) * 32 + i) +: 8] = saturate(x);
                end
            end
            8, 9, 10: begin     // tmax, targmax, tsum into r1, then stored
                best = 0;
                sum = 0;
                for (int i = 0; i < 32; i++) begin
                    if (word_lane(a, i) > word_lane(a, best)) best = i;
                    sum += longint'(word_lane(a, i));
                end
                r_type(kind == 8 ? INSTR_TMAX : kind == 9 ? INSTR_TARGMAX : INSTR_TSUM, 1, ra, 0);
                i_type(INSTR_S64, 1, 0, SCALARS + 8 * scalar_count);
                scalars[scalar_count++] = kind == 8 ? longint'(word_lane(a, best))
                    : kind == 9 ? longint'(best) : sum;
            end
            11: begin           // tcast of a small negative or positive number
                imm = int'($urandom_range(0, 16000)) - 8000;
                i_type(INSTR_ADDI, 2, 0, imm);
                r_type(INSTR_TCAST, rd, 2, 0);
                d = {32{32'(imm)}};
            end
            default: begin      // reload from the data, so that values do not all saturate
                i_type(INSTR_TLD, rd, 0, DATA + 128 * ra);
                for (int i = 0; i < 128; i++) d[8*i +: 8] = mem.bytes[DATA + 128 * ra + i];
            end
        endcase
        if (!(kind inside {8, 9, 10})) model[rd] = d;
    endtask

    task automatic random_operations();
        clear_memory();
        scalar_count = 0;
        next_address = int'(RESET_PC);
        for (int r = 0; r < REGISTERS; r++) begin
            for (int i = 0; i < 128; i++) begin
                mem.bytes[DATA + 128 * r + i] = 8'($urandom);
                model[r][8*i +: 8] = mem.bytes[DATA + 128 * r + i];
            end
            i_type(INSTR_TLD, r, 0, DATA + 128 * r);
        end
        for (int i = 0; i < OPERATIONS; i++)
            random_operation();
        for (int r = 0; r < REGISTERS; r++)
            i_type(INSTR_TSD, r, 0, OUT + 128 * r);
        r_type(INSTR_TSYNC, 0, 0, 0);
        i_type(INSTR_ADDI, 1, 0, 1);
        i_type(INSTR_S8, 1, 0, DONE);
        i_type(INSTR_JAL, 0, 0, 0);    // jump to itself

        run(DONE);
        for (int r = 0; r < REGISTERS; r++)
            for (int i = 0; i < 128; i++)
                if (mem.bytes[OUT + 128 * r + i] !== model[r][8*i +: 8]) begin
                    if (failures < 10)
                        $error("random: q%0d byte %0d expected=0x%02h actual=0x%02h",
                            r, i, model[r][8*i +: 8], mem.bytes[OUT + 128 * r + i]);
                    failures++;
                end
        for (int i = 0; i < scalar_count; i++) begin
            logic [63:0] actual;
            for (int j = 0; j < 8; j++) actual[8*j +: 8] = mem.bytes[SCALARS + 8 * i + j];
            if (actual !== scalars[i]) begin
                if (failures < 10)
                    $error("random: reduction %0d expected=%0d actual=%0d", i, scalars[i], $signed(actual));
                failures++;
            end
        end
    endtask

    initial begin
        for (int i = 0; i < 32; i++)
            dut.rf.registers[i] = 64'd0;

        shared_program();
        for (int round = 0; round < 5; round++)
            random_operations();

        if (failures != 0) $fatal(1, "tensor_tb: %0d failures", failures);
        $display("tensor_tb passed");
        $finish;
    end
endmodule
