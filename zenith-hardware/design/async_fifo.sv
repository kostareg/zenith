`timescale 1ns / 1ps

/**
 * @brief FIFO between two clocks, in block RAM, with Gray-coded pointers
 *
 * The oldest word is on read_data while read_valid is high; read_pop takes it. The writer
 * must not write when write_free is zero. write_free lags behind the reader, so it is never
 * more than the space there really is. Each reset is synchronous to its own clock, and both
 * sides must be reset together.
 */
module async_fifo #(
    parameter int WIDTH = 512,
    parameter int DEPTH_BITS = 7
) (
    input  logic                write_clock,
    input  logic                write_reset,
    input  logic                write,
    input  logic [WIDTH-1:0]    write_data,
    output logic [DEPTH_BITS:0] write_free,

    input  logic                read_clock,
    input  logic                read_reset,
    output logic                read_valid,
    output logic [WIDTH-1:0]    read_data,
    input  logic                read_pop
);
    localparam int DEPTH = 1 << DEPTH_BITS;
    typedef logic [DEPTH_BITS:0] pointer_t;   // one bit more than the index: full is not empty

    function automatic pointer_t to_gray(input pointer_t value);
        return value ^ (value >> 1);
    endfunction

    function automatic pointer_t from_gray(input pointer_t value);
        pointer_t result;
        for (int i = 0; i <= DEPTH_BITS; i++) result[i] = ^(value >> i);
        return result;
    endfunction

    (* ram_style = "block" *) logic [WIDTH-1:0] mem [0:DEPTH-1];

    pointer_t write_pointer, write_gray, read_pointer, read_gray;
    (* ASYNC_REG = "TRUE" *) pointer_t read_gray_sync1, read_gray_sync2;
    (* ASYNC_REG = "TRUE" *) pointer_t write_gray_sync1, write_gray_sync2;

    always_ff @(posedge write_clock) begin
        read_gray_sync1 <= read_gray;
        read_gray_sync2 <= read_gray_sync1;
        if (write) mem[write_pointer[DEPTH_BITS-1:0]] <= write_data;
        if (write_reset) begin
            write_pointer <= '0;
            write_gray <= '0;
        end else if (write) begin
            write_pointer <= write_pointer + 1'b1;
            write_gray <= to_gray(write_pointer + 1'b1);
        end
    end

    assign write_free = pointer_t'(DEPTH) - (write_pointer - from_gray(read_gray_sync2));

    logic load;
    assign load = read_gray != write_gray_sync2 && (!read_valid || read_pop);

    always_ff @(posedge read_clock) begin
        write_gray_sync1 <= write_gray;
        write_gray_sync2 <= write_gray_sync1;
        if (load) read_data <= mem[read_pointer[DEPTH_BITS-1:0]];
        if (read_reset) begin
            read_pointer <= '0;
            read_gray <= '0;
            read_valid <= 1'b0;
        end else if (load) begin
            read_pointer <= read_pointer + 1'b1;
            read_gray <= to_gray(read_pointer + 1'b1);
            read_valid <= 1'b1;
        end else if (read_pop) begin
            read_valid <= 1'b0;
        end
    end
endmodule
