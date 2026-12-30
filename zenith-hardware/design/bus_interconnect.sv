`timescale 1ns / 1ps

/**
 * @brief connects the processor to the device selected by the address
 *
 * Device i is selected when (addr & MASK[i]) == BASE[i], and sees the address with
 * the masked bits cleared. Unmapped addresses read as zero and ignore writes.
 */
module bus_interconnect
    import bus_pkg::*;
#(
    parameter int DEVICES = 2,
    parameter logic [DEVICES-1:0][63:0] BASE = '0,
    parameter logic [DEVICES-1:0][63:0] MASK = '1
) (
    input  logic     clock,
    input  logic     reset,
    input  bus_req_t bus_req,
    output bus_rsp_t bus_rsp,
    output bus_req_t device_req [DEVICES],
    input  bus_rsp_t device_rsp [DEVICES]
);
    logic [DEVICES-1:0] hit, selected;
    logic pending;          // a request has been accepted and not yet answered
    logic unmapped;         // and no device will answer it

    for (genvar i = 0; i < DEVICES; i++) begin : devices
        assign hit[i] = (bus_req.addr & MASK[i]) == BASE[i];

        always_comb begin
            device_req[i] = bus_req;
            device_req[i].valid = bus_req.valid && hit[i] && !pending;
            device_req[i].addr = bus_req.addr & ~MASK[i];
        end
    end

    always_comb begin
        bus_rsp.ready = !pending;
        bus_rsp.valid = unmapped;
        bus_rsp.rdata = 64'd0;
        for (int i = 0; i < DEVICES; i++) begin
            if (hit[i]) bus_rsp.ready = !pending && device_rsp[i].ready;
            if (selected[i]) begin
                bus_rsp.valid = device_rsp[i].valid;
                bus_rsp.rdata = device_rsp[i].rdata;
            end
        end
    end

    always_ff @(posedge clock) begin
        unmapped <= 1'b0;
        if (reset) begin
            pending <= 1'b0;
            selected <= '0;
        end else if (bus_req.valid && bus_rsp.ready) begin
            pending <= 1'b1;
            selected <= hit;
            unmapped <= hit == '0;
        end else if (bus_rsp.valid) begin
            pending <= 1'b0;
            selected <= '0;
        end
    end
endmodule
