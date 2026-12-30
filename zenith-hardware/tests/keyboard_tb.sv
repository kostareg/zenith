`timescale 1ns / 1ps

module keyboard_tb #(
    parameter bit finish_on_done = 1'b1
);

    localparam logic [3:0] STATUS_CONTROL = 4'h0;
    localparam logic [3:0] KEY_EVENT      = 4'h4;
    localparam logic [3:0] FIFO_COUNT     = 4'h8;

    localparam logic [31:0] STATUS_READY      = 32'h0000_0001;
    localparam logic [31:0] STATUS_FULL       = 32'h0000_0002;
    localparam logic [31:0] STATUS_OVERFLOW   = 32'h0000_0004;
    localparam logic [31:0] STATUS_ENABLE     = 32'h0000_0008;
    localparam logic [31:0] STATUS_CLEAR_FIFO = 32'h0000_0010;
    localparam logic [31:0] EXPECTED_EVENT    = 32'h0001_0004;     // A pressed

    // scan codes of A to Z, and of 1 to 9 and 0: usage IDs 0x04 and 0x1E onwards
    localparam logic [7:0] LETTERS [0:25] = '{
        8'h1C, 8'h32, 8'h21, 8'h23, 8'h24, 8'h2B, 8'h34, 8'h33, 8'h43, 8'h3B, 8'h42, 8'h4B, 8'h3A,
        8'h31, 8'h44, 8'h4D, 8'h15, 8'h2D, 8'h1B, 8'h2C, 8'h3C, 8'h2A, 8'h1D, 8'h22, 8'h35, 8'h1A};
    localparam logic [7:0] DIGITS [0:9] = '{
        8'h16, 8'h1E, 8'h26, 8'h25, 8'h2E, 8'h36, 8'h3D, 8'h3E, 8'h46, 8'h45};

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1;
    logic ps2_data = 1'b1;

    logic s_apb_psel = 1'b0;
    logic s_apb_penable = 1'b0;
    logic s_apb_pwrite = 1'b0;
    logic [3:0] s_apb_paddr = 4'h0;
    logic [31:0] s_apb_pwdata = 32'h0;
    logic s_apb_pready;
    logic [31:0] s_apb_prdata;
    logic s_apb_pslverr;

    int failures = 0;

    keyboard dut (
        .clock(clock),
        .reset(reset),
        .ps2_clock(ps2_clock),
        .ps2_data(ps2_data),
        .s_apb_psel(s_apb_psel),
        .s_apb_penable(s_apb_penable),
        .s_apb_pwrite(s_apb_pwrite),
        .s_apb_paddr(s_apb_paddr),
        .s_apb_pwdata(s_apb_pwdata),
        .s_apb_pready(s_apb_pready),
        .s_apb_prdata(s_apb_prdata),
        .s_apb_pslverr(s_apb_pslverr)
    );

    task automatic reset_dut();
        begin
            reset = 1'b1;
            s_apb_psel = 1'b0;
            s_apb_penable = 1'b0;
            s_apb_pwrite = 1'b0;
            s_apb_paddr = 4'h0;
            s_apb_pwdata = 32'h0;
            ps2_clock = 1'b1;
            ps2_data = 1'b1;
            repeat (5) @(posedge clock);
            reset = 1'b0;
            repeat (2) @(posedge clock);
        end
    endtask

    task automatic apb_write(
        input logic [3:0] addr,
        input logic [31:0] data
    );
        int cycles;
        begin
            cycles = 0;
            @(negedge clock);
            s_apb_paddr = addr;
            s_apb_pwdata = data;
            s_apb_pwrite = 1'b1;
            s_apb_psel = 1'b1;
            s_apb_penable = 1'b0;

            @(negedge clock);
            s_apb_penable = 1'b1;

            while (s_apb_pready !== 1'b1 && cycles < 10) begin
                @(posedge clock);
                #1;
                cycles++;
            end

            if (cycles >= 10) begin
                $error("APB write timed out: addr=0x%0h data=0x%08h", addr, data);
                failures++;
            end

            if (s_apb_pslverr !== 1'b0) begin
                $error("APB write signaled slave error: addr=0x%0h data=0x%08h", addr, data);
                failures++;
            end

            @(posedge clock);
            @(negedge clock);
            s_apb_psel = 1'b0;
            s_apb_penable = 1'b0;
            s_apb_pwrite = 1'b0;
            s_apb_pwdata = 32'h0;
        end
    endtask

    task automatic apb_read(
        input logic [3:0] addr,
        output logic [31:0] data
    );
        int cycles;
        begin
            cycles = 0;
            @(negedge clock);
            s_apb_paddr = addr;
            s_apb_pwdata = 32'h0;
            s_apb_pwrite = 1'b0;
            s_apb_psel = 1'b1;
            s_apb_penable = 1'b0;

            @(negedge clock);
            s_apb_penable = 1'b1;

            while (s_apb_pready !== 1'b1 && cycles < 10) begin
                @(posedge clock);
                #1;
                cycles++;
            end

            if (cycles >= 10) begin
                $error("APB read timed out: addr=0x%0h", addr);
                failures++;
                data = 32'hx;
            end else begin
                data = s_apb_prdata;
            end

            if (s_apb_pslverr !== 1'b0) begin
                $error("APB read signaled slave error: addr=0x%0h", addr);
                failures++;
            end

            @(posedge clock);
            @(negedge clock);
            s_apb_psel = 1'b0;
            s_apb_penable = 1'b0;
        end
    endtask

    task automatic check_apb_read(
        input string name,
        input logic [3:0] addr,
        input logic [31:0] expected
    );
        logic [31:0] actual;
        begin
            apb_read(addr, actual);
            if (actual !== expected) begin
                $error("%s failed: expected=0x%08h actual=0x%08h", name, expected, actual);
                failures++;
            end
        end
    endtask

    task automatic ps2_drive_bit(input logic bit_value);
        begin
            ps2_data = bit_value;
            repeat (2) @(posedge clock);
            ps2_clock = 1'b0;
            repeat (4) @(posedge clock);
            ps2_clock = 1'b1;
            repeat (4) @(posedge clock);
        end
    endtask

    task automatic ps2_send_byte(input logic [7:0] scan_code);
        logic parity;
        begin
            parity = ~(^scan_code);

            ps2_drive_bit(1'b0);
            for (int i = 0; i < 8; i++)
                ps2_drive_bit(scan_code[i]);
            ps2_drive_bit(parity);
            ps2_drive_bit(1'b1);

            ps2_data = 1'b1;
            ps2_clock = 1'b1;
            repeat (4) @(posedge clock);
        end
    endtask

    task automatic ps2_send_frame(input logic [7:0] scan_code, input logic bad_parity, input logic stop);
        ps2_drive_bit(1'b0);
        for (int i = 0; i < 8; i++)
            ps2_drive_bit(scan_code[i]);
        ps2_drive_bit(~(^scan_code) ^ bad_parity);
        ps2_drive_bit(stop);
        ps2_data = 1'b1;
        repeat (4) @(posedge clock);
    endtask

    // the next event, or nothing
    task automatic expect_event(input string name, input logic [7:0] usage_id,
            input logic is_pressed, input logic is_repeat);
        check_apb_read(name, KEY_EVENT, {14'd0, is_repeat, is_pressed, 8'd0, usage_id});
    endtask

    task automatic expect_nothing(input string name);
        check_apb_read(name, FIFO_COUNT, 32'd0);
    endtask

    // press and release one key, with or without the E0 prefix
    task automatic tap(input logic is_extended, input logic [7:0] scan_code, input logic [7:0] usage_id);
        string name;
        name = $sformatf("key %s%02h", is_extended ? "E0 " : "", scan_code);
        if (is_extended) ps2_send_byte(8'hE0);
        ps2_send_byte(scan_code);
        expect_event({name, " press"}, usage_id, 1'b1, 1'b0);
        if (is_extended) ps2_send_byte(8'hE0);
        ps2_send_byte(8'hF0);
        ps2_send_byte(scan_code);
        expect_event({name, " release"}, usage_id, 1'b0, 1'b0);
        expect_nothing({name, " sends two events"});
    endtask

    task automatic test_decoding();
        reset_dut();
        apb_write(STATUS_CONTROL, STATUS_ENABLE);

        for (int i = 0; i < 26; i++) tap(1'b0, LETTERS[i], 8'h04 + 8'(i));
        for (int i = 0; i < 10; i++) tap(1'b0, DIGITS[i], 8'h1E + 8'(i));
        tap(1'b0, 8'h5A, 8'h28);    // Enter
        tap(1'b0, 8'h29, 8'h2C);    // Space
        tap(1'b0, 8'h83, 8'h40);    // F7, the one code above 0x7F
        tap(1'b0, 8'h12, 8'hE1);    // left Shift
        tap(1'b0, 8'h14, 8'hE0);    // left Control
        tap(1'b1, 8'h14, 8'hE4);    // right Control
        tap(1'b1, 8'h75, 8'h52);    // up
        tap(1'b0, 8'h75, 8'h60);    // keypad 8: the same code without the prefix

        // held keys repeat, independently of each other
        ps2_send_byte(8'h1C);
        ps2_send_byte(8'h1C);
        ps2_send_byte(8'h32);
        ps2_send_byte(8'h32);
        ps2_send_byte(8'hF0);
        ps2_send_byte(8'h1C);
        ps2_send_byte(8'h1C);
        expect_event("A down", 8'h04, 1'b1, 1'b0);
        expect_event("A repeats", 8'h04, 1'b1, 1'b1);
        expect_event("B down", 8'h05, 1'b1, 1'b0);
        expect_event("B repeats", 8'h05, 1'b1, 1'b1);
        expect_event("A up", 8'h04, 1'b0, 1'b0);
        expect_event("A down again", 8'h04, 1'b1, 1'b0);

        // Print Screen comes with a fake shift, which is not a key
        ps2_send_byte(8'hE0); ps2_send_byte(8'h12); ps2_send_byte(8'hE0); ps2_send_byte(8'h7C);
        expect_event("Print Screen down", 8'h46, 1'b1, 1'b0);
        expect_nothing("fake shift press");
        ps2_send_byte(8'hE0); ps2_send_byte(8'hF0); ps2_send_byte(8'h7C);
        ps2_send_byte(8'hE0); ps2_send_byte(8'hF0); ps2_send_byte(8'h12);
        expect_event("Print Screen up", 8'h46, 1'b0, 1'b0);
        expect_nothing("fake shift release");

        ps2_send_byte(8'hE1); ps2_send_byte(8'h14); ps2_send_byte(8'h77); ps2_send_byte(8'hE1);
        ps2_send_byte(8'hF0); ps2_send_byte(8'h14); ps2_send_byte(8'hF0); ps2_send_byte(8'h77);
        expect_event("Pause down", 8'h48, 1'b1, 1'b0);
        expect_event("Pause up", 8'h48, 1'b0, 1'b0);
        expect_nothing("Pause sends two events");

        ps2_send_byte(8'hAA);       // self-test passed
        ps2_send_byte(8'h00);       // keyboard overrun
        expect_nothing("bytes that are not keys");

        // a damaged frame drops the prefix before it, so the next key is not misread
        ps2_send_byte(8'hF0);
        ps2_send_frame(8'h21, 1'b1, 1'b1);
        ps2_send_byte(8'h21);
        expect_event("press after a damaged release", 8'h06, 1'b1, 1'b0);

        // a key pressed while disabled is still known to be held
        apb_write(STATUS_CONTROL, 32'd0);
        ps2_send_byte(8'h23);
        apb_write(STATUS_CONTROL, STATUS_ENABLE);
        ps2_send_byte(8'h23);
        expect_event("held since disabled", 8'h07, 1'b1, 1'b1);
    endtask

    initial begin
        reset_dut();

        check_apb_read("reset status", STATUS_CONTROL, 32'h0000_0000);
        check_apb_read("reset fifo count", FIFO_COUNT, 32'h0000_0000);
        check_apb_read("empty key event", KEY_EVENT, 32'h0000_0000);

        ps2_send_byte(8'h1C);
        check_apb_read("disabled keyboard ignores PS/2 events", FIFO_COUNT, 32'h0000_0000);
        ps2_send_byte(8'hF0);
        ps2_send_byte(8'h1C);

        apb_write(STATUS_CONTROL, STATUS_ENABLE);
        check_apb_read("enable bit is readable", STATUS_CONTROL, STATUS_ENABLE);

        ps2_send_byte(8'h1C);
        check_apb_read("one queued event count", FIFO_COUNT, 32'h0000_0001);
        check_apb_read("ready after event", STATUS_CONTROL, STATUS_ENABLE | STATUS_READY);
        check_apb_read("read pops key event", KEY_EVENT, EXPECTED_EVENT);
        check_apb_read("count after pop", FIFO_COUNT, 32'h0000_0000);
        check_apb_read("empty event after pop", KEY_EVENT, 32'h0000_0000);

        ps2_send_byte(8'h1D);
        ps2_send_byte(8'h1E);
        check_apb_read("two queued events count", FIFO_COUNT, 32'h0000_0002);
        apb_write(STATUS_CONTROL, STATUS_ENABLE | STATUS_CLEAR_FIFO);
        repeat (2) @(posedge clock);
        check_apb_read("clear FIFO count", FIFO_COUNT, 32'h0000_0000);
        check_apb_read("clear FIFO status", STATUS_CONTROL, STATUS_ENABLE);

        for (int i = 0; i < 16; i++)
            ps2_send_byte(LETTERS[i]);
        check_apb_read("full FIFO count", FIFO_COUNT, 32'h0000_0010);
        check_apb_read("full FIFO status", STATUS_CONTROL, STATUS_ENABLE | STATUS_READY | STATUS_FULL);
        ps2_send_byte(LETTERS[16]);
        check_apb_read("overflow status", STATUS_CONTROL, STATUS_ENABLE | STATUS_READY | STATUS_FULL | STATUS_OVERFLOW);
        check_apb_read("overflow preserves count", FIFO_COUNT, 32'h0000_0010);
        apb_write(STATUS_CONTROL, STATUS_ENABLE | STATUS_OVERFLOW);
        check_apb_read("clear overflow status", STATUS_CONTROL, STATUS_ENABLE | STATUS_READY | STATUS_FULL);

        apb_write(STATUS_CONTROL, STATUS_ENABLE | STATUS_CLEAR_FIFO);
        ps2_send_frame(8'h1C, 1'b1, 1'b1);
        check_apb_read("bad parity is dropped", FIFO_COUNT, 32'h0000_0000);
        ps2_send_frame(8'h1C, 1'b0, 1'b0);
        check_apb_read("bad stop bit is dropped", FIFO_COUNT, 32'h0000_0000);
        ps2_send_byte(8'h1C);
        check_apb_read("good frame after bad ones", FIFO_COUNT, 32'h0000_0001);

        ps2_drive_bit(1'b0);
        ps2_drive_bit(1'b1);
        ps2_drive_bit(1'b1);
        reset_dut();
        apb_write(STATUS_CONTROL, STATUS_ENABLE);
        ps2_send_byte(8'h1C);
        check_apb_read("reset abandons a partial frame", FIFO_COUNT, 32'h0000_0001);

        test_decoding();

        if (failures == 0)
            $display("All keyboard tests passed.");
        else
            $fatal(1, "%0d keyboard test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
