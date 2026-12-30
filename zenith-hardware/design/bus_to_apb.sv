`timescale 1ns / 1ps

/**
 * @brief connects a device with 32-bit APB registers to the memory bus
 *
 * Each 32-bit half of the bus word that is accessed becomes one APB transfer, low
 * half first. APB3 has no byte strobes, so a write reaches a register only if it
 * includes the register's lowest byte; bytes not written are passed as zero.
 */
module bus_to_apb
    import bus_pkg::*;
(
    input  logic        clock,
    input  logic        reset,
    input  bus_req_t    bus_req,
    output bus_rsp_t    bus_rsp,

    output logic        apb_psel,
    output logic        apb_penable,
    output logic        apb_pwrite,
    output logic [3:0]  apb_paddr,
    output logic [31:0] apb_pwdata,
    input  logic        apb_pready,
    input  logic [31:0] apb_prdata
);
    typedef enum logic [1:0] {IDLE, SETUP, ACCESS, RESPOND} state_t;
    state_t state;

    logic write_q, offset_8, high, high_needed;
    logic [63:0] wdata_q, rdata;

    logic [63:0] masked_wdata;
    always_comb
        for (int i = 0; i < 8; i++)
            masked_wdata[8*i +: 8] = bus_req.strb[i] ? bus_req.wdata[8*i +: 8] : 8'd0;

    logic low_accessed, high_accessed;
    assign low_accessed  = bus_req.write ? bus_req.strb[0] : |bus_req.strb[3:0];
    assign high_accessed = bus_req.write ? bus_req.strb[4] : |bus_req.strb[7:4];

    assign apb_psel    = state == SETUP || state == ACCESS;
    assign apb_penable = state == ACCESS;
    assign apb_pwrite  = write_q;
    assign apb_paddr   = {offset_8, high, 2'b00};
    assign apb_pwdata  = high ? wdata_q[63:32] : wdata_q[31:0];

    assign bus_rsp.ready = state == IDLE;
    assign bus_rsp.valid = state == RESPOND;
    assign bus_rsp.rdata = rdata;

    always_ff @(posedge clock) begin
        if (reset) begin
            state <= IDLE;
        end else case (state)
            IDLE: if (bus_req.valid) begin
                write_q     <= bus_req.write;
                offset_8    <= bus_req.addr[3];
                wdata_q     <= masked_wdata;
                high        <= !low_accessed;
                high_needed <= high_accessed;
                rdata       <= 64'd0;
                state       <= low_accessed || high_accessed ? SETUP : RESPOND;
            end
            SETUP: state <= ACCESS;
            ACCESS: if (apb_pready) begin
                if (high) rdata[63:32] <= apb_prdata;
                else      rdata[31:0]  <= apb_prdata;

                if (!high && high_needed) begin
                    high  <= 1'b1;
                    state <= SETUP;
                end else begin
                    state <= RESPOND;
                end
            end
            RESPOND: state <= IDLE;
        endcase
    end
endmodule
