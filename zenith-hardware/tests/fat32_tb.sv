`timescale 1ns / 1ps

import soc_pkg::*;

// the FAT32 reader and program loading on the whole system, with the card model.
// Runs the programs of zenith-emulator/tests against the same image, and expects the
// same output. Run from zenith-hardware, after make has built build/sd.
module fat32_tb;

    reg clock = 0;
    always #4 clock = ~clock;       // 125 MHz, as on the board

    localparam int CLKS_PER_BIT = 8;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    logic sd_clk, sd_mosi, sd_miso, sd_cs_n;
    logic fb_enable;
    logic fb_vblank = 1'b0;         // no display
    bus_pkg::bus_req_t ram_req;
    bus_pkg::bus_rsp_t ram_rsp = '0;
    int failures = 0;

    soc #(
        .RAM_BYTES(1 << 20),
        .RESET_PC(64'h80000),
        .UART_CLKS_PER_BIT(CLKS_PER_BIT),
        .SD_POWER_UP(100)
    ) dut (.*);

    sd_card_model card (.*);

    string output_text = "";
    always begin
        logic [7:0] value;
        @(negedge uart_tx);
        repeat (CLKS_PER_BIT / 2) @(posedge clock);
        for (int i = 0; i < 8; i++) begin
            repeat (CLKS_PER_BIT) @(posedge clock);
            value[i] = uart_tx;
        end
        repeat (CLKS_PER_BIT) @(posedge clock);
        output_text = $sformatf("%s%c", output_text, value);
    end

    function automatic string read_text(input string path);
        int file, value;
        string text = "";
        file = $fopen(path, "rb");
        if (file == 0) $fatal(1, "cannot open %s", path);
        value = $fgetc(file);
        while (value != -1) begin
            text = $sformatf("%s%c", text, 8'(value));
            value = $fgetc(file);
        end
        $fclose(file);
        return text;
    endfunction

    task automatic store_byte(input int address, input logic [7:0] value);
        dut.block_ram.ram.mem[address / 8][8 * (address % 8) +: 8] = value;
    endtask

    // puts a Zelf program in memory, as the boot loader would
    task automatic load(input string path);
        int file, data_size, code_size;
        logic [7:0] header [40];

        file = $fopen(path, "rb");
        if (file == 0) $fatal(1, "cannot open %s", path);
        for (int i = 0; i < 40; i++) header[i] = 8'($fgetc(file));
        data_size = {header[19], header[18], header[17], header[16]};
        code_size = {header[27], header[26], header[25], header[24]};
        for (int i = 0; i < data_size; i++) store_byte(i, 8'($fgetc(file)));
        for (int i = 0; i < code_size; i++) store_byte(32'h80000 + i, 8'($fgetc(file)));
        $fclose(file);
    endtask

    task automatic run(input string name);
        string expected;
        int length;

        reset = 1'b1;
        card.reset();
        repeat (5) @(posedge clock);
        load({"build/sd/", name, ".zlf"});
        output_text = "";
        reset = 1'b0;

        // the file ends with a newline that the expected output of the program has too
        expected = read_text({"../zenith-emulator/tests/expected/", name, ".txt"});
        length = expected.len();
        for (int i = 0; output_text.len() < length && i < 200_000_000; i++)
            @(posedge clock);
        repeat (20 * CLKS_PER_BIT) @(posedge clock);

        if (output_text != expected) begin
            $error("%s: expected \"%s\", got \"%s\" (pc=0x%016h)", name, expected, output_text, dut.processor.pc);
            failures++;
        end
    endtask

    initial begin
        card.open("build/sd/disk.img");

        run("read");
        run("parent");

        if (failures + card.failures == 0)
            $display("All FAT32 tests passed.");
        else
            $fatal(1, "%0d FAT32 test(s) failed.", failures + card.failures);
        $finish;
    end
endmodule
