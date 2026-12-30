`timescale 1ns / 1ps

/**
 * @brief turns a byte-addressed, little-endian access into bus requests
 *
 * An access that crosses an 8-byte boundary becomes two requests. Pulse start for
 * one cycle while idle; done is high for one cycle when the access has finished.
 *
 * @param width 00=8-bit, 01=16-bit, 10=32-bit, 11=64-bit
 * @param rdata sign-extended load result, valid with done
 */
module load_store_unit
    import bus_pkg::*;
(
    input  logic        clock,
    input  logic        reset,
    input  logic        start,
    input  logic        write,
    input  logic [63:0] addr,
    input  logic [1:0]  width,
    input  logic [63:0] wdata,
    output logic        done,
    output logic [63:0] rdata,
    output bus_req_t    bus_req,
    input  bus_rsp_t    bus_rsp
);
    typedef enum logic [1:0] {IDLE, REQUEST, RESPONSE, FINISH} state_t;
    state_t state;

    logic         second;       // on the second of two requests
    logic         write_q;
    logic [63:0]  addr_q;
    logic [1:0]   width_q;
    logic [15:0]  strb_q;       // byte lanes over both 8-byte words
    logic [127:0] wdata_q;
    logic [63:0]  rdata_low, rdata_high;

    logic [15:0] width_mask;
    always_comb case (width)
        2'b00:   width_mask = 16'h0001;
        2'b01:   width_mask = 16'h0003;
        2'b10:   width_mask = 16'h000F;
        default: width_mask = 16'h00FF;
    endcase

    assign bus_req.valid = state == REQUEST;
    assign bus_req.write = write_q;
    assign bus_req.addr  = {addr_q[63:3], 3'b000};
    assign bus_req.wdata = second ? wdata_q[127:64] : wdata_q[63:0];
    assign bus_req.strb  = second ? strb_q[15:8] : strb_q[7:0];

    logic [63:0] aligned;
    assign aligned = 64'({rdata_high, rdata_low} >> {addr_q[2:0], 3'b000});

    always_ff @(posedge clock) begin
        done <= 1'b0;
        if (reset) begin
            state <= IDLE;
        end else case (state)
            IDLE: if (start) begin
                second  <= 1'b0;
                write_q <= write;
                addr_q  <= addr;
                width_q <= width;
                strb_q  <= width_mask << addr[2:0];
                wdata_q <= {64'd0, wdata} << {addr[2:0], 3'b000};
                state   <= REQUEST;
            end
            REQUEST: if (bus_rsp.ready) state <= RESPONSE;
            RESPONSE: if (bus_rsp.valid) begin
                if (second) rdata_high <= bus_rsp.rdata;
                else        rdata_low  <= bus_rsp.rdata;

                if (!second && strb_q[15:8] != 8'd0) begin
                    second <= 1'b1;
                    addr_q[63:3] <= addr_q[63:3] + 61'd1;
                    state  <= REQUEST;
                end else begin
                    state <= FINISH;
                end
            end
            FINISH: begin
                case (width_q)
                    2'b00:   rdata <= {{56{aligned[7]}}, aligned[7:0]};
                    2'b01:   rdata <= {{48{aligned[15]}}, aligned[15:0]};
                    2'b10:   rdata <= {{32{aligned[31]}}, aligned[31:0]};
                    default: rdata <= aligned;
                endcase
                done  <= 1'b1;
                state <= IDLE;
            end
        endcase
    end
endmodule
