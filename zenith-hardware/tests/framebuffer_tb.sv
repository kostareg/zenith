`timescale 1ns / 1ps

import zenith_instructions::*;
import soc_pkg::*;

// the framebuffer on the whole system at 1920x1080: a program draws through the processor and
// turns the display on, and the picture is read back from the VGA pins.
module framebuffer_tb;

    reg clock = 0;
    always #4 clock = ~clock;               // 125 MHz
    reg pixel_clock = 0;
    always #3.367 pixel_clock = ~pixel_clock;   // 148.5 MHz

    localparam int WIDTH = 1920, HEIGHT = 1080;
    localparam int H_TOTAL = 2200, V_TOTAL = 1125;
    localparam int FRAME_BYTES = WIDTH * HEIGHT * 3;
    localparam logic [29:0] BASE = FB_PIXEL_BASE[29:0];

    logic memory_reset = 1'b1;
    logic released = 1'b0;                  // the testbench lets the processor start
    logic clear_done;
    logic reset;                            // of the processor and bridge
    assign reset = !clear_done || !released;

    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    logic sd_clk, sd_mosi, sd_cs_n;
    logic sd_miso = 1'b1;
    logic fb_enable, fb_vblank;
    bus_pkg::bus_req_t ram_req;
    bus_pkg::bus_rsp_t ram_rsp;
    int failures = 0;

    soc #(
        .RAM_BYTES(1 << 30),
        .EXTERNAL_RAM(1'b1),
        .RESET_PC(ROM_BASE)
    ) dut (.*);

    logic axi_awvalid, axi_awready, axi_wvalid, axi_wready, axi_bvalid, axi_bready;
    logic axi_arvalid, axi_arready, axi_rvalid, axi_rready;
    logic [29:0] axi_awaddr, axi_araddr;
    logic [511:0] axi_wdata, axi_rdata;
    logic [63:0] axi_wstrb;
    axi_bridge bridge (.clock, .reset, .bus_req(ram_req), .bus_rsp(ram_rsp), .*);

    logic ddr_awvalid, ddr_awready, ddr_wvalid, ddr_wready, ddr_bvalid, ddr_bready;
    logic ddr_arvalid, ddr_arready, ddr_rvalid, ddr_rready, ddr_rlast;
    logic [3:0] ddr_arid, ddr_rid;
    logic [7:0] ddr_arlen;
    logic [29:0] ddr_awaddr, ddr_araddr;
    logic [511:0] ddr_wdata, ddr_rdata;
    logic [63:0] ddr_wstrb;

    logic [1:0] vga_r, vga_b;
    logic [2:0] vga_g;
    logic vga_hs, vga_vs;

    framebuffer video (
        .clock(clock),
        .reset(memory_reset),
        .clear_done(clear_done),
        .pixel_clock(pixel_clock),
        .pixel_locked(1'b1),
        .enable(fb_enable),
        .vblank(fb_vblank),
        .vga_r, .vga_g, .vga_b, .vga_hs, .vga_vs,
        .s_axi_awvalid(axi_awvalid), .s_axi_awready(axi_awready), .s_axi_awaddr(axi_awaddr),
        .s_axi_wvalid(axi_wvalid), .s_axi_wready(axi_wready), .s_axi_wdata(axi_wdata), .s_axi_wstrb(axi_wstrb),
        .s_axi_bvalid(axi_bvalid), .s_axi_bready(axi_bready),
        .s_axi_arvalid(axi_arvalid), .s_axi_arready(axi_arready), .s_axi_araddr(axi_araddr),
        .s_axi_rvalid(axi_rvalid), .s_axi_rready(axi_rready), .s_axi_rdata(axi_rdata),
        .m_axi_awvalid(ddr_awvalid), .m_axi_awready(ddr_awready), .m_axi_awaddr(ddr_awaddr),
        .m_axi_wvalid(ddr_wvalid), .m_axi_wready(ddr_wready), .m_axi_wdata(ddr_wdata), .m_axi_wstrb(ddr_wstrb),
        .m_axi_bvalid(ddr_bvalid), .m_axi_bready(ddr_bready),
        .m_axi_arvalid(ddr_arvalid), .m_axi_arready(ddr_arready), .m_axi_arid(ddr_arid),
        .m_axi_araddr(ddr_araddr), .m_axi_arlen(ddr_arlen),
        .m_axi_rvalid(ddr_rvalid), .m_axi_rready(ddr_rready), .m_axi_rid(ddr_rid),
        .m_axi_rlast(ddr_rlast), .m_axi_rdata(ddr_rdata)
    );

    axi_memory_model memory (
        .clock(clock),
        .reset(memory_reset),
        .axi_awvalid(ddr_awvalid), .axi_awready(ddr_awready), .axi_awaddr(ddr_awaddr),
        .axi_wvalid(ddr_wvalid), .axi_wready(ddr_wready), .axi_wdata(ddr_wdata), .axi_wstrb(ddr_wstrb),
        .axi_bvalid(ddr_bvalid), .axi_bready(ddr_bready),
        .axi_arvalid(ddr_arvalid), .axi_arready(ddr_arready), .axi_araddr(ddr_araddr),
        .axi_arid(ddr_arid), .axi_arlen(ddr_arlen),
        .axi_rvalid(ddr_rvalid), .axi_rready(ddr_rready), .axi_rid(ddr_rid), .axi_rlast(ddr_rlast),
        .axi_rdata(ddr_rdata)
    );

    // ---- the program ----

    int words = 0;

    task automatic emit(input logic [31:0] instruction);
        dut.rom.mem[words / 2][32 * (words % 2) +: 32] = instruction;
        words++;
    endtask

    task automatic i_type(input logic [6:0] opcode, input int field1, input int field2, input int imm);
        emit({15'(imm), 5'(field2), 5'(field1), opcode});
    endtask

    task automatic r_type(input logic [6:0] opcode, input int rd, input int rs1, input int rs2);
        emit({10'd0, 5'(rs2), 5'(rs1), 5'(rd), opcode});
    endtask

    // the picture the testbench expects, by byte offset in the framebuffer
    logic [7:0] image [0:FRAME_BYTES-1];

    function automatic logic [7:0] pattern(input int i);
        return 8'((i * 7) ^ (i >> 8) ^ (i >> 16));
    endfunction

    // the program stores the low byte of r14 = 0xC5 to these
    localparam int DRAWN = 9;
    int drawn [DRAWN] = '{0, 1, 2, 63, 64, 65, FRAME_BYTES - 3, FRAME_BYTES - 2, FRAME_BYTES - 1};

    task automatic build_program;
        // r10 = keyboard, r11 = framebuffer registers, r12 = first pixel, r13 = end of the pixels
        i_type(INSTR_ADDI, 10, 0, -1536);
        i_type(INSTR_MULI, 10, 10, 4096);
        i_type(INSTR_ADDI, 11, 10, 5120);
        i_type(INSTR_ADDI, 12, 0, 17);
        i_type(INSTR_MULI, 12, 12, 4096);
        i_type(INSTR_ADDI, 12, 12, 1024);
        r_type(INSTR_ADD, 12, 12, 10);
        i_type(INSTR_ADDI, 13, 0, 6075);
        i_type(INSTR_MULI, 13, 13, 1024);
        r_type(INSTR_ADD, 13, 13, 12);
        i_type(INSTR_ADDI, 14, 0, 'hC5);
        i_type(INSTR_ADDI, 15, 0, 1);

        i_type(INSTR_L32, 2, 11, 0);                // resolution
        i_type(INSTR_L32, 3, 11, 4);                // status before enabling
        foreach (drawn[i])
            if (drawn[i] < 100) i_type(INSTR_S8, 14, 12, drawn[i]);
            else i_type(INSTR_S8, 14, 13, drawn[i] - FRAME_BYTES);
        i_type(INSTR_L64, 4, 12, 64);               // pixels read back
        i_type(INSTR_ADDI, 5, 0, 2);
        i_type(INSTR_S32, 5, 11, 4);                // enable
        i_type(INSTR_L32, 16, 11, 4);

        // wait for the vertical blank to begin, then to end
        i_type(INSTR_L32, 6, 11, 4);
        r_type(INSTR_AND, 6, 6, 15);
        i_type(INSTR_BEQ, 6, 0, -8);
        i_type(INSTR_ADDI, 18, 0, 1);
        i_type(INSTR_L32, 6, 11, 4);
        r_type(INSTR_AND, 6, 6, 15);
        i_type(INSTR_BNE, 6, 0, -8);
        i_type(INSTR_ADDI, 19, 0, 1);

        // then use RAM for ever, sharing it with the display; r21 counts wrong reads
        i_type(INSTR_ADDI, 7, 7, 1);
        i_type(INSTR_S64, 7, 0, 64);
        i_type(INSTR_L64, 8, 0, 64);
        i_type(INSTR_BEQ, 8, 7, 8);
        i_type(INSTR_ADDI, 21, 21, 1);
        i_type(INSTR_BEQ, 0, 0, -20);
    endtask

    // ---- the monitor ----

    // h_count and v_count count from the leading edges of the syncs
    int h_count = 0, v_count = 0, h_width = 0, v_width = 0;
    logic hs_q = 1'b0, vs_q = 1'b0;
    logic timing_known = 1'b0, line_known = 1'b0;
    int timing_errors = 0;
    int frames = 0;                 // vertical syncs seen
    int wrong, black_lines, lit_after_black, bad_lines, lines;
    int line_wrong, line_lit;

    task automatic timing_error(input string what, input int value);
        if (timing_errors < 5) $error("%s is %0d", what, value);
        timing_errors++;
    endtask

    int since_hs = 0, since_vs = 0;
    always @(negedge pixel_clock) begin
        int x, y;
        since_hs++;
        since_vs++;
        if (vga_hs && !hs_q) begin
            if (line_known && since_hs != H_TOTAL) timing_error("line length", since_hs);
            line_known = 1'b1;
            since_hs = 0;
            v_count++;
        end
        if (!vga_hs && hs_q && since_hs != 44) timing_error("hsync width", since_hs);
        if (vga_vs && !vs_q) begin
            if (timing_known && since_vs != H_TOTAL * V_TOTAL) timing_error("frame length", since_vs);
            timing_known = frames > 0 || timing_known;
            since_vs = 0;
            v_count = 0;
            frames++;
        end
        if (!vga_vs && vs_q && since_vs != 5 * H_TOTAL) timing_error("vsync width", since_vs);
        hs_q = vga_hs;
        vs_q = vga_vs;

        // 148 + 44 clocks from the sync to the first pixel, 36 + 5 lines to the first line
        x = since_hs - (44 + 148);
        y = v_count - (5 + 36);
        if (frames > 0 && x >= 0 && x < WIDTH && y >= 0 && y < HEIGHT) begin
            int i;
            logic [6:0] actual, expected;
            i = (y * WIDTH + x) * 3;
            actual = {vga_r, vga_g, vga_b};
            expected = {image[i][7:6], image[i+1][7:5], image[i+2][7:6]};
            if (x == 0) begin
                line_wrong = 0;
                line_lit = 0;
            end
            if (actual !== expected) begin
                line_wrong++;
                wrong++;
            end
            if (actual !== 7'd0) line_lit++;
            if (x == WIDTH - 1) begin
                lines++;
                if (line_lit == 0) black_lines++;
                else if (black_lines > 0) lit_after_black++;
                if (line_wrong != 0 && line_lit != 0) bad_lines++;
            end
        end else if ({vga_r, vga_g, vga_b} !== 7'd0) begin
            timing_error("colour outside the picture", int'({vga_r, vga_g, vga_b}));
        end
    end

    // from one vertical sync to the next, which holds one whole picture
    task automatic watch_frame;
        @(posedge vga_vs);
        #1;
        wrong = 0;
        black_lines = 0;
        lit_after_black = 0;
        bad_lines = 0;
        lines = 0;
    endtask

    task automatic end_frame;
        repeat (V_TOTAL - 4) @(posedge vga_hs);     // just past the last line of the picture
    endtask

    task automatic check(input string name, input logic ok);
        if (ok !== 1'b1) begin
            $error("%s failed (wrong=%0d black=%0d lit_after_black=%0d bad=%0d)",
                name, wrong, black_lines, lit_after_black, bad_lines);
            failures++;
        end
    endtask

    task automatic check_register(input string name, input int index, input logic [63:0] expected);
        if (dut.processor.rf.registers[index] !== expected) begin
            $error("%s failed: r%0d expected=0x%016h actual=0x%016h",
                name, index, expected, dut.processor.rf.registers[index]);
            failures++;
        end
    endtask

    initial begin
        int not_cleared = 0;

        for (int i = 0; i < 32; i++)
            dut.processor.rf.registers[i] = 64'd0;
        build_program();

        repeat (5) @(posedge clock);
        memory_reset = 1'b0;
        wait (clear_done);

        // memory the model was never written to reads as ones
        for (int w = 0; w < FRAME_BYTES / 64; w++)
            if (!memory.words.exists(32'(BASE[29:6]) + w) || memory.words[32'(BASE[29:6]) + w] !== '0)
                not_cleared++;
        check("framebuffer cleared", not_cleared == 0);
        check("nothing else written", memory.words.num() == FRAME_BYTES / 64);

        for (int i = 0; i < FRAME_BYTES; i++) begin
            image[i] = pattern(i);
            memory.words[32'(BASE[29:6]) + i / 64][8 * (i % 64) +: 8] = image[i];
        end
        foreach (drawn[i]) image[drawn[i]] = 8'hC5;
        released = 1'b1;

        wait (dut.processor.rf.registers[19] === 64'd1);
        check_register("resolution", 2, 64'h0438_0780);
        check("status before enabling", dut.processor.rf.registers[3][63:1] == '0);
        check_register("pixels read back", 4,
            {pattern(71), pattern(70), pattern(69), pattern(68), pattern(67), pattern(66), 8'hC5, 8'hC5});
        check("status after enabling", dut.processor.rf.registers[16][1] === 1'b1);
        check_register("saw the vertical blank", 18, 64'd1);

        watch_frame();
        end_frame();
        check("picture", wrong == 0 && lines == HEIGHT);
        watch_frame();
        end_frame();
        check("second picture", wrong == 0 && lines == HEIGHT);

        // the memory stops answering reads for a while in the middle of a frame
        watch_frame();
        repeat (400) @(posedge vga_hs);
        force memory.axi_arready = 1'b0;
        repeat (100) @(posedge vga_hs);
        release memory.axi_arready;
        repeat (V_TOTAL - 504) @(posedge vga_hs);
        check("a stalled frame goes black", black_lines > 500 && lit_after_black == 0 && bad_lines <= 1);
        watch_frame();
        end_frame();
        check("the frame after a stall", wrong == 0);

        force video.enable = 1'b0;
        watch_frame();
        end_frame();
        check("black when disabled", black_lines == HEIGHT);
        release video.enable;
        watch_frame();
        watch_frame();
        end_frame();
        check("enabled again", wrong == 0);

        check_register("RAM during display", 21, 64'd0);
        check("RAM kept being used", dut.processor.rf.registers[7] > 64'd1000);
        check("timing", timing_errors == 0);

        if (failures == 0)
            $display("All framebuffer tests passed.");
        else
            $fatal(1, "%0d framebuffer test(s) failed.", failures);
        $finish;
    end

endmodule
