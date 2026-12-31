`timescale 1ns / 1ps

/**
 * @brief an SD card in SPI mode, holding the contents of an image file
 *
 * It checks what a real card would insist on: the wake-up clocks, the CRC of CMD0 and
 * CMD8, a clock of at most 400 kHz until it is started, and the order of the commands.
 *
 * @param MIN_SLOW_PERIOD the shortest clock period allowed while starting, in ns
 */
module sd_card_model #(
    parameter int MIN_SLOW_PERIOD = 2500
) (
    input  logic sd_clk,
    input  logic sd_mosi,
    output logic sd_miso,
    input  logic sd_cs_n
);
    // set by the testbench before reset ends
    bit inserted = 1'b1;
    bit high_capacity = 1'b1;
    bit version_2 = 1'b1;
    int ignored_resets = 0;     // CMD0s to leave unanswered

    int file = 0;
    int sectors = 0;
    int failures = 0;

    function automatic void open(input string path);
        file = $fopen(path, "rb");
        if (file == 0) $fatal(1, "cannot open %s", path);
        void'($fseek(file, 0, 2));
        sectors = $ftell(file) / 512;
    endfunction

    bit idle = 1'b0;            // CMD0 received
    bit started = 1'b0;         // ACMD41 finished
    bit app = 1'b0;             // the last command was CMD55
    int op_cond_tries = 0;
    int wake_clocks = 0;

    function automatic void reset();
        idle = 0;
        started = 0;
        app = 0;
        op_cond_tries = 0;
        wake_clocks = 0;
    endfunction

    byte unsigned replies[$];
    logic [7:0] in_shift, out_shift = 8'hFF;
    int in_bits = 0, out_bits = 0;
    byte unsigned command[6];
    int command_bytes = 0;
    realtime last_edge = 0;

    assign sd_miso = sd_cs_n || !inserted ? 1'b1 : out_shift[7];

    function automatic void check(input bit ok, input string what);
        if (!ok) begin
            $error("SD card: %s", what);
            failures++;
        end
    endfunction

    function automatic void reply(input byte unsigned r1);
        replies.push_back(8'hFF);   // the card takes a while
        replies.push_back(r1);
    endfunction

    function automatic void execute();
        int index;
        logic [31:0] argument;
        longint block;
        byte unsigned status;
        bit was_app;

        index = command[0] & 8'h3F;
        argument = {command[1], command[2], command[3], command[4]};
        status = started ? 8'h00 : 8'h01;
        was_app = app;
        app = 0;

        if (index != 0 && !idle) return;    // still in native mode: no answer
        case (index)
            0: begin
                check(command[5] == 8'h95, "bad CRC for CMD0");
                check(wake_clocks >= 74, "too few clocks before CMD0");
                if (ignored_resets > 0) ignored_resets--;
                else begin
                    idle = 1;
                    started = 0;
                    reply(8'h01);
                end
            end
            8: begin
                check(command[5] == 8'h87, "bad CRC for CMD8");
                if (!version_2) reply(8'h05);
                else begin
                    reply(8'h01);
                    replies.push_back(0);
                    replies.push_back(0);
                    replies.push_back(8'(argument[11:8]));
                    replies.push_back(argument[7:0]);
                end
            end
            55: begin app = 1; reply(status); end
            41: begin
                check(was_app, "CMD41 without CMD55");
                check(argument[30] == version_2, "wrong host capacity bit");
                op_cond_tries++;
                // a high capacity card stays busy for a host that does not support it
                if (op_cond_tries >= 3 && (!high_capacity || argument[30])) started = 1;
                reply(started ? 8'h00 : 8'h01);
            end
            58: begin
                reply(status);
                replies.push_back({1'b1, high_capacity, 6'd0});
                replies.push_back(8'hFF);
                replies.push_back(8'h80);
                replies.push_back(8'h00);
            end
            16: begin
                check(argument == 512, "block length is not 512");
                reply(status);
            end
            17: begin
                check(started, "read before the card was started");
                if (!high_capacity) check(argument[8:0] == 0, "byte address is not a sector");
                block = high_capacity ? argument : argument / 512;
                if (block >= sectors) reply(8'h40);
                else begin
                    reply(8'h00);
                    repeat (3) replies.push_back(8'hFF);
                    replies.push_back(8'hFE);
                    void'($fseek(file, int'(block * 512), 0));
                    repeat (512) replies.push_back(8'($fgetc(file)));
                    replies.push_back(8'h12);   // the CRC, not checked
                    replies.push_back(8'h34);
                end
            end
            default: reply(8'h04);
        endcase
    endfunction

    always @(posedge sd_clk) begin
        if (!started && last_edge != 0)
            check($realtime - last_edge >= MIN_SLOW_PERIOD, "clock too fast while starting");
        last_edge = $realtime;

        if (sd_cs_n) begin
            if (sd_mosi) wake_clocks++;
            in_bits = 0;
            command_bytes = 0;
        end else if (inserted) begin
            in_shift = {in_shift[6:0], sd_mosi};
            in_bits++;
            if (in_bits == 8) begin
                in_bits = 0;
                // a command starts with the bits 01, anything else is filler
                if (command_bytes > 0 || in_shift[7:6] == 2'b01) begin
                    command[command_bytes] = in_shift;
                    command_bytes++;
                    if (command_bytes == 6) begin
                        command_bytes = 0;
                        replies.delete();
                        execute();
                    end
                end
            end
        end
    end

    // the card changes its output on the falling edge
    always @(negedge sd_clk) begin
        if (!sd_cs_n) begin
            out_bits++;
            if (out_bits == 8) begin
                out_bits = 0;
                out_shift = replies.size() > 0 ? replies.pop_front() : 8'hFF;
            end else begin
                out_shift = {out_shift[6:0], 1'b1};
            end
        end
    end

    always @(posedge sd_cs_n) begin
        out_shift = 8'hFF;
        out_bits = 0;
        replies.delete();
    end
endmodule
