`timescale 1ns / 1ps

/**
 * @brief AXI4 memory for tests, standing in for the DDR3 controller: 512-bit beats,
 *        single writes, INCR read bursts, random backpressure on every channel and random latency
 */
module axi_memory_model (
    input  logic         clock,
    input  logic         reset,          // abandons accesses in flight, keeps the contents
    input  logic         axi_awvalid,
    output logic         axi_awready,
    input  logic [29:0]  axi_awaddr,
    input  logic         axi_wvalid,
    output logic         axi_wready,
    input  logic [511:0] axi_wdata,
    input  logic [63:0]  axi_wstrb,
    output logic         axi_bvalid,
    input  logic         axi_bready,
    input  logic         axi_arvalid,
    output logic         axi_arready,
    input  logic [29:0]  axi_araddr,
    input  logic [3:0]   axi_arid,
    input  logic [7:0]   axi_arlen,
    output logic [3:0]   axi_rid,
    output logic         axi_rlast,
    output logic         axi_rvalid,
    input  logic         axi_rready,
    output logic [511:0] axi_rdata
);
    // only the words that have been written; others read as ones, as memory is not zeroed
    logic [511:0] words [int unsigned];

    logic got_address = 1'b0, got_data = 1'b0, reading = 1'b0;
    logic [29:0] write_address, read_address;
    logic [511:0] write_data;
    logic [7:0] beats_left;
    logic [3:0] read_id;
    logic [63:0] write_strobe;

    initial begin
        axi_awready = 1'b0;
        axi_wready = 1'b0;
        axi_arready = 1'b0;
        axi_bvalid = 1'b0;
        axi_rvalid = 1'b0;
    end

    // a master may not withdraw or change a request before it is accepted
    logic aw_waiting = 1'b0, w_waiting = 1'b0, ar_waiting = 1'b0;
    logic [29:0] aw_held;
    logic [41:0] ar_held;
    logic [575:0] w_held;
    always @(posedge clock) begin
        if (aw_waiting && !(axi_awvalid && axi_awaddr === aw_held)) $fatal(1, "write address changed");
        if (w_waiting && !(axi_wvalid && {axi_wstrb, axi_wdata} === w_held)) $fatal(1, "write data changed");
        if (ar_waiting && !(axi_arvalid && {axi_arid, axi_arlen, axi_araddr} === ar_held)) $fatal(1, "read address changed");
        aw_waiting <= !reset && axi_awvalid && !axi_awready;
        w_waiting <= !reset && axi_wvalid && !axi_wready;
        ar_waiting <= !reset && axi_arvalid && !axi_arready;
        aw_held <= axi_awaddr;
        w_held <= {axi_wstrb, axi_wdata};
        ar_held <= {axi_arid, axi_arlen, axi_araddr};
    end

    always @(posedge clock) begin
        axi_awready <= !got_address && $urandom_range(0, 2) == 0;
        axi_wready <= !got_data && $urandom_range(0, 2) == 0;
        axi_arready <= !reading && $urandom_range(0, 2) == 0;

        if (axi_awvalid && axi_awready) begin
            if (axi_awaddr[5:0] != 6'd0) $fatal(1, "unaligned write address");
            write_address <= axi_awaddr;
            got_address <= 1'b1;
            axi_awready <= 1'b0;
        end
        if (axi_wvalid && axi_wready) begin
            write_data <= axi_wdata;
            write_strobe <= axi_wstrb;
            got_data <= 1'b1;
            axi_wready <= 1'b0;
        end
        if (got_address && got_data && !axi_bvalid && $urandom_range(0, 3) == 0) begin
            logic [511:0] word;
            word = words.exists(32'(write_address[29:6])) ? words[32'(write_address[29:6])] : '1;
            for (int i = 0; i < 64; i++)
                if (write_strobe[i]) word[8*i +: 8] = write_data[8*i +: 8];
            words[32'(write_address[29:6])] = word;
            axi_bvalid <= 1'b1;
        end
        if (axi_bvalid && axi_bready) begin
            axi_bvalid <= 1'b0;
            got_address <= 1'b0;
            got_data <= 1'b0;
        end

        if (axi_arvalid && axi_arready) begin
            if (axi_araddr[5:0] != 6'd0) $fatal(1, "unaligned read address");
            if (int'(axi_araddr[11:0]) + 64 * (int'(axi_arlen) + 1) > 4096) $fatal(1, "burst crosses 4 KiB");
            read_address <= axi_araddr;
            read_id <= axi_arid;
            beats_left <= axi_arlen;
            reading <= 1'b1;
            axi_arready <= 1'b0;
        end
        if (reading && !axi_rvalid && $urandom_range(0, 3) == 0) begin
            axi_rdata <= words.exists(32'(read_address[29:6])) ? words[32'(read_address[29:6])] : '1;
            axi_rid <= read_id;
            axi_rlast <= beats_left == 8'd0;
            axi_rvalid <= 1'b1;
        end
        if (axi_rvalid && axi_rready) begin
            axi_rvalid <= 1'b0;
            if (axi_rlast) reading <= 1'b0;
            read_address <= read_address + 30'd64;
            beats_left <= beats_left - 8'd1;
        end

        if (reset) begin
            {axi_awready, axi_wready, axi_arready, axi_bvalid, axi_rvalid} <= '0;
            {got_address, got_data, reading} <= '0;
        end
    end
endmodule
