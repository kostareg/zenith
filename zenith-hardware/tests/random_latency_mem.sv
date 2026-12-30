`timescale 1ns / 1ps

/**
 * @brief bus memory for tests: random stalls and latency, and checks of the master
 */
module random_latency_mem
    import bus_pkg::*;
#(
    parameter int unsigned BYTES = 4096
) (
    input  logic     clock,
    input  bus_req_t bus_req,
    output bus_rsp_t bus_rsp
);
    logic [7:0] bytes [0:BYTES-1];

    logic ready = 1'b0, valid = 1'b0, pending = 1'b0, stalled = 1'b0;
    logic [63:0] rdata;
    bus_req_t held;
    int delay;

    assign bus_rsp.ready = ready;
    assign bus_rsp.valid = valid;
    assign bus_rsp.rdata = rdata;

    always @(posedge clock) begin
        valid <= 1'b0;
        ready <= !pending && $urandom_range(0, 2) != 0;

        if (stalled && bus_req !== held) $fatal(1, "request changed while waiting for ready");
        stalled <= bus_req.valid && !ready;
        held <= bus_req;

        if (bus_req.valid && ready) begin
            if (bus_req.addr[2:0] != 3'd0) $fatal(1, "unaligned address 0x%016h", bus_req.addr);
            if (bus_req.addr >= 64'(BYTES)) $fatal(1, "address 0x%016h out of range", bus_req.addr);
            for (int i = 0; i < 8; i++) begin
                if (bus_req.write && bus_req.strb[i])
                    bytes[int'(bus_req.addr) + i] <= bus_req.wdata[8*i +: 8];
                rdata[8*i +: 8] <= bytes[int'(bus_req.addr) + i];
            end
            ready <= 1'b0;
            pending <= 1'b1;
            delay <= $urandom_range(0, 4);
        end else if (pending) begin
            if (delay == 0) begin
                valid <= 1'b1;
                pending <= 1'b0;
            end else begin
                delay <= delay - 1;
            end
        end
    end
endmodule
