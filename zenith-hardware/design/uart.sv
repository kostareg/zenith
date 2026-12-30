`timescale 1ns / 1ps

/**
 * @brief serial port, 8N1, with a 16-byte receive FIFO
 *
 * @param CLKS_PER_BIT clock cycles per bit, the clock frequency over the baud rate
 */
module uart
    import uart_mmio_pkg::*;
#(
    parameter int unsigned CLKS_PER_BIT = 125_000_000 / 115_200
) (
    input  logic        clock,
    input  logic        reset,

    input  logic        rx,
    output logic        tx,

    // MMIO
    input  logic        s_apb_psel,
    input  logic        s_apb_penable,
    input  logic        s_apb_pwrite,
    input  logic [3:0]  s_apb_paddr,
    input  logic [31:0] s_apb_pwdata,
    output logic        s_apb_pready,
    output logic [31:0] s_apb_prdata,
    output logic        s_apb_pslverr
);
    localparam int unsigned TIMER_BITS = $clog2(CLKS_PER_BIT);
    localparam logic [TIMER_BITS-1:0] BIT_TIME = TIMER_BITS'(CLKS_PER_BIT - 1);
    localparam logic [TIMER_BITS-1:0] HALF_BIT_TIME = TIMER_BITS'(CLKS_PER_BIT / 2);

    uart_mmio__in_t hwif_in;
    uart_mmio__out_t hwif_out;

    uart_mmio regs (
        .clk(clock),
        .rst(reset),
        .s_apb_psel,
        .s_apb_penable,
        .s_apb_pwrite,
        .s_apb_paddr,
        .s_apb_pwdata,
        .s_apb_pready,
        .s_apb_prdata,
        .s_apb_pslverr,
        .hwif_in,
        .hwif_out
    );

    logic apb_done;
    assign apb_done = s_apb_psel && s_apb_penable && s_apb_pready;

    // receiver: sample each bit in its middle
    logic [2:0] rx_sync = '1;
    always_ff @(posedge clock) rx_sync <= {rx_sync[1:0], rx};

    logic receiving;
    logic [TIMER_BITS-1:0] rx_timer;
    logic [3:0] rx_bit;         // 0 is the start bit, 9 the stop bit
    logic [7:0] rx_shift;
    logic received;

    always_ff @(posedge clock) begin
        received <= 1'b0;
        if (reset) begin
            receiving <= 1'b0;
        end else if (!receiving) begin
            if (rx_sync[2:1] == 2'b10) begin
                receiving <= 1'b1;
                rx_timer <= HALF_BIT_TIME;
                rx_bit <= 4'd0;
            end
        end else if (rx_timer != '0) begin
            rx_timer <= rx_timer - 1'b1;
        end else begin
            rx_timer <= BIT_TIME;
            rx_bit <= rx_bit + 4'd1;
            if (rx_bit == 4'd0) begin
                if (rx_sync[2]) receiving <= 1'b0;      // only a glitch
            end else if (rx_bit == 4'd9) begin
                receiving <= 1'b0;
                received <= rx_sync[2];                 // drop a bad stop bit
            end else begin
                rx_shift <= {rx_sync[2], rx_shift[7:1]};
            end
        end
    end

    // receive FIFO
    logic [7:0] fifo [0:15];
    logic [3:0] read_index, write_index;
    logic [4:0] count;
    logic empty, full, push, pop;
    assign empty = count == 5'd0;
    assign full = count == 5'd16;
    assign pop = apb_done && !s_apb_pwrite && s_apb_paddr == 4'h4 && !empty;
    assign push = received && (!full || pop);

    always_ff @(posedge clock) begin
        if (push) fifo[write_index] <= rx_shift;
        if (reset) begin
            read_index <= 4'd0;
            write_index <= 4'd0;
            count <= 5'd0;
        end else begin
            if (push) write_index <= write_index + 4'd1;
            if (pop) read_index <= read_index + 4'd1;
            count <= count + 5'(push) - 5'(pop);
        end
    end

    // transmitter: start bit, data, stop bit, shifted out from the right
    logic [9:0] tx_shift;
    logic [3:0] tx_bits;        // bits left to send
    logic [TIMER_BITS-1:0] tx_timer;
    logic send;
    assign send = apb_done && s_apb_pwrite && s_apb_paddr == 4'h8 && tx_bits == 4'd0;
    assign tx = tx_bits == 4'd0 ? 1'b1 : tx_shift[0];

    always_ff @(posedge clock) begin
        if (reset) begin
            tx_bits <= 4'd0;
        end else if (send) begin
            tx_shift <= {1'b1, s_apb_pwdata[7:0], 1'b0};
            tx_bits <= 4'd10;
            tx_timer <= BIT_TIME;
        end else if (tx_bits != 4'd0) begin
            if (tx_timer != '0) begin
                tx_timer <= tx_timer - 1'b1;
            end else begin
                tx_timer <= BIT_TIME;
                tx_shift <= {1'b1, tx_shift[9:1]};
                tx_bits <= tx_bits - 4'd1;
            end
        end
    end

    assign hwif_in.status.rx_ready.next = !empty;
    assign hwif_in.status.tx_ready.next = tx_bits == 4'd0;
    assign hwif_in.status.rx_overflow.hwset = received && full && !pop;
    assign hwif_in.rx_data.data.next = empty ? 8'd0 : fifo[read_index];
endmodule
