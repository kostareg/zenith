`timescale 1ns / 1ps

/**
 * @brief block RAM on the memory bus
 *
 * With READ_ONLY set, writes are ignored and the contents come from INIT_FILE.
 * Addresses at or above BYTES read as zero and ignore writes. The read data passes
 * through a second register, for timing across the many block RAMs of a large memory.
 *
 * @param BYTES     size, a power of two
 * @param READ_ONLY ignore writes
 * @param INIT_FILE $readmemh file of 64-bit words, or none
 */
module bram
    import bus_pkg::*;
#(
    parameter int unsigned BYTES = 1 << 20,
    parameter bit          READ_ONLY = 1'b0,
    parameter              INIT_FILE = ""
) (
    input  logic     clock,
    input  logic     reset,
    input  bus_req_t bus_req,
    output bus_rsp_t bus_rsp
);
    localparam int unsigned WORDS = BYTES / 8;
    localparam int unsigned INDEX_BITS = $clog2(WORDS);

    // cascaded block RAMs fail DRC REQP-1962 here: multiplex their outputs instead
    (* ram_style = "block", cascade_height = 1 *) logic [63:0] mem [0:WORDS-1];

    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    logic [INDEX_BITS-1:0] index;
    logic in_range, accept;
    assign index    = bus_req.addr[3 +: INDEX_BITS];
    assign in_range = bus_req.addr[63:3+INDEX_BITS] == '0;

    logic reading, responding, reading_in_range;
    logic [63:0] read_word, rdata;

    assign accept = bus_req.valid && bus_rsp.ready && !reset;

    assign bus_rsp.ready = !reading && !responding;
    assign bus_rsp.valid = responding;
    assign bus_rsp.rdata = rdata;

    always_ff @(posedge clock) begin
        if (accept) begin
            if (!READ_ONLY && bus_req.write && in_range)
                for (int i = 0; i < 8; i++)
                    if (bus_req.strb[i]) mem[index][8*i +: 8] <= bus_req.wdata[8*i +: 8];
            read_word <= mem[index];
            reading_in_range <= in_range;
        end
        rdata <= reading_in_range ? read_word : 64'd0;

        reading    <= accept;
        responding <= reading && !reset;
    end
endmodule
