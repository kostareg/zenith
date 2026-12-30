`timescale 1ns / 1ps

/**
 * @brief connects the 64-bit memory bus to the 512-bit AXI4 port of the DDR3 controller
 *
 * Every request is one full-width beat: the controller does not support narrow bursts.
 * Address bits 5:3 select the 64-bit lane, and write strobes leave the other lanes alone.
 */
module axi_bridge
    import bus_pkg::*;
(
    input  logic         clock,
    input  logic         reset,
    input  bus_req_t     bus_req,
    output bus_rsp_t     bus_rsp,

    output logic         axi_awvalid,
    input  logic         axi_awready,
    output logic [29:0]  axi_awaddr,
    output logic         axi_wvalid,
    input  logic         axi_wready,
    output logic [511:0] axi_wdata,
    output logic [63:0]  axi_wstrb,
    input  logic         axi_bvalid,
    output logic         axi_bready,
    output logic         axi_arvalid,
    input  logic         axi_arready,
    output logic [29:0]  axi_araddr,
    input  logic         axi_rvalid,
    output logic         axi_rready,
    input  logic [511:0] axi_rdata
);
    typedef enum logic [1:0] {IDLE, REQUEST, RESPONSE, DONE} state_t;
    state_t state;

    logic write_q, address_sent, data_sent;
    logic [29:0] addr_q;
    logic [63:0] wdata_q, rdata;
    logic [7:0] strb_q;

    logic [2:0] lane;
    assign lane = addr_q[5:3];

    assign axi_awvalid = state == REQUEST && write_q && !address_sent;
    assign axi_wvalid  = state == REQUEST && write_q && !data_sent;
    assign axi_arvalid = state == REQUEST && !write_q;
    assign axi_awaddr  = {addr_q[29:6], 6'd0};
    assign axi_araddr  = {addr_q[29:6], 6'd0};
    assign axi_wdata   = {8{wdata_q}};
    assign axi_wstrb   = 64'(strb_q) << {lane, 3'b000};
    assign axi_bready  = state == RESPONSE && write_q;
    assign axi_rready  = state == RESPONSE && !write_q;

    assign bus_rsp.ready = state == IDLE;
    assign bus_rsp.valid = state == DONE;
    assign bus_rsp.rdata = rdata;

    // the write address and write data channels are accepted independently
    logic address_done, data_done;
    assign address_done = address_sent || axi_awready;
    assign data_done    = data_sent || axi_wready;

    always_ff @(posedge clock) begin
        if (reset) begin
            state <= IDLE;
        end else case (state)
            IDLE: if (bus_req.valid) begin
                write_q <= bus_req.write;
                addr_q <= bus_req.addr[29:0];
                wdata_q <= bus_req.wdata;
                strb_q <= bus_req.strb;
                address_sent <= 1'b0;
                data_sent <= 1'b0;
                state <= REQUEST;
            end
            REQUEST: if (write_q) begin
                address_sent <= address_done;
                data_sent <= data_done;
                if (address_done && data_done) state <= RESPONSE;
            end else if (axi_arready) begin
                state <= RESPONSE;
            end
            RESPONSE: if (write_q) begin
                if (axi_bvalid) state <= DONE;
            end else if (axi_rvalid) begin
                rdata <= axi_rdata[{lane, 6'd0} +: 64];
                state <= DONE;
            end
            DONE: state <= IDLE;
        endcase
    end
endmodule
