`timescale 1ns / 1ps

/**
 * @brief VGA timing and pixels, on the pixel clock. The defaults are 1920x1080 at 60 Hz.
 *
 * Pixels are 3 bytes (red, green, blue) packed into 512-bit words, taken from a FIFO.
 * Every line is a whole number of words. At the start of the vertical blank the FIFO is
 * emptied for DRAIN_LINES lines, then start_toggle asks for the next frame, so a frame
 * that ran out of data does not shift the ones after it.
 *
 * The outputs carry the top bits of each channel, as many as the board's DAC has.
 */
module vga #(
    parameter int H_ACTIVE = 1920,
    parameter int H_FRONT = 88,
    parameter int H_SYNC = 44,
    parameter int H_BACK = 148,
    parameter int V_ACTIVE = 1080,
    parameter int V_FRONT = 4,
    parameter int V_SYNC = 5,
    parameter int V_BACK = 36,
    parameter int DRAIN_LINES = 20
) (
    input  logic         clock,
    input  logic         reset,
    input  logic         enable,        // from another clock domain

    input  logic         word_valid,    // the FIFO of pixel data
    input  logic [511:0] word,
    output logic         word_pop,

    output logic         vblank,
    output logic         stop_toggle,   // changes when the frame's data is no longer wanted
    output logic         start_toggle,  // changes when the next frame's data is wanted

    output logic [1:0]   vga_r,
    output logic [2:0]   vga_g,
    output logic [1:0]   vga_b,
    output logic         vga_hs,
    output logic         vga_vs
);
    localparam int H_TOTAL = H_ACTIVE + H_FRONT + H_SYNC + H_BACK;
    localparam int V_TOTAL = V_ACTIVE + V_FRONT + V_SYNC + V_BACK;

    (* ASYNC_REG = "TRUE" *) logic enable_sync1, enable_sync2;
    always_ff @(posedge clock) begin
        enable_sync1 <= enable;
        enable_sync2 <= enable_sync1;
    end

    // stage 0: position, and which bytes of the data the pixel is in
    logic [$clog2(H_TOTAL)-1:0] h;
    logic [$clog2(V_TOTAL)-1:0] v;
    logic active, line_end, stop, start;
    assign active   = int'(h) < H_ACTIVE && int'(v) < V_ACTIVE;
    assign line_end = int'(h) == H_TOTAL - 1;
    assign stop     = h == '0 && int'(v) == V_ACTIVE;
    assign start    = h == '0 && int'(v) == V_ACTIVE + DRAIN_LINES;

    logic [511:0] current;      // the word the pixel starts in; the next one is at the FIFO's head
    logic current_valid;
    logic [5:0] offset;         // of the pixel's first byte in current
    logic draining, starved;
    logic show;                 // this frame's data was asked for

    logic [6:0] after;
    logic last_of_word, available, consume;
    assign after        = 7'(offset) + 7'd3;
    assign last_of_word = after >= 7'd64;
    assign available    = current_valid && (after <= 7'd64 || word_valid);
    assign consume      = active && show && !starved && available;

    // take the head: to begin with, when current is used up, and to empty the FIFO
    assign word_pop = word_valid && (draining || (show && !starved && !current_valid) || (consume && last_of_word));

    // a pixel may straddle two words: keep the 10 bytes from the 8-byte boundary before it
    logic [1023:0] both;
    assign both = {word, current};

    // stage 1
    logic [79:0] window;
    logic [2:0] window_offset;
    logic window_visible, hs1, vs1;

    // stage 2
    logic [23:0] pixel;
    assign pixel = window_visible ? window[{window_offset, 3'b000} +: 24] : 24'd0;

    always_ff @(posedge clock) begin
        window <= both[{offset[5:3], 6'd0} +: 80];
        window_offset <= offset[2:0];
        window_visible <= consume && enable_sync2;
        hs1 <= int'(h) >= H_ACTIVE + H_FRONT && int'(h) < H_ACTIVE + H_FRONT + H_SYNC;
        vs1 <= int'(v) >= V_ACTIVE + V_FRONT && int'(v) < V_ACTIVE + V_FRONT + V_SYNC;

        vga_r <= pixel[7:6];
        vga_g <= pixel[15:13];
        vga_b <= pixel[23:22];
        vga_hs <= hs1;
        vga_vs <= vs1;

        vblank <= int'(v) >= V_ACTIVE;

        if (word_pop && !draining) current <= word;

        if (reset) begin
            h <= '0;
            v <= ($bits(v))'(V_ACTIVE);     // start in the blank, ahead of the first request for data
            current_valid <= 1'b0;
            offset <= '0;
            draining <= 1'b1;
            starved <= 1'b0;
            show <= 1'b0;
            stop_toggle <= 1'b0;
            start_toggle <= 1'b0;
        end else begin
            h <= line_end ? '0 : h + 1'b1;
            if (line_end) v <= int'(v) == V_TOTAL - 1 ? '0 : v + 1'b1;

            if (consume) offset <= after[5:0];
            if (consume && last_of_word) current_valid <= word_valid;
            else if (word_pop && !draining) current_valid <= 1'b1;

            // ran out: the rest of the frame is black
            if (active && show && !available) starved <= 1'b1;

            if (stop) begin
                stop_toggle <= !stop_toggle;
                draining <= 1'b1;
                current_valid <= 1'b0;
                offset <= '0;
                starved <= 1'b0;
                show <= 1'b0;
            end
            if (start) begin
                draining <= 1'b0;
                show <= enable_sync2;
                if (enable_sync2) start_toggle <= !start_toggle;
            end
        end
    end
endmodule
