`timescale 1ns / 1ps

/**
 * @brief processor and memory
 *
 * @param trace the processor's bus requests, for observation
 */
module soc
    import bus_pkg::*;
#(
    parameter int unsigned RAM_BYTES = 1 << 20
) (
    input  logic     clock,
    input  logic     reset,
    output bus_req_t trace
);
    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    assign trace = bus_req;

    cpu processor (
        .clock(clock),
        .reset(reset),
        .bus_req(bus_req),
        .bus_rsp(bus_rsp)
    );

    bram #(.BYTES(RAM_BYTES)) ram (
        .clock(clock),
        .reset(reset),
        .bus_req(bus_req),
        .bus_rsp(bus_rsp)
    );
endmodule
