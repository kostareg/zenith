`timescale 1ns / 1ps

/**
 * @brief the framebuffer in main memory, and its VGA output
 *
 * Sits between the processor's AXI bridge (s_axi) and the memory controller (m_axi):
 *  - after reset it writes zeros over the framebuffer, then raises clear_done. The
 *    processor must be held in reset until then, as the clear has the write channels.
 *  - every frame it reads the framebuffer in bursts into a FIFO, which vga.sv shows.
 *    Reads are shared with the processor: its ID is 0 and the video's is 1.
 *
 * The timing parameters are those of vga.sv. A line must be a whole number of 64-byte
 * words, a frame a whole number of bursts, and BASE aligned to a burst.
 */
module framebuffer #(
    parameter logic [29:0] BASE = 30'h3FA1_1400,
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
    input  logic         clock,         // the memory controller's
    input  logic         reset,         // high until the memory can be used
    output logic         clear_done,

    input  logic         pixel_clock,
    input  logic         pixel_locked,  // pixel_clock is good
    input  logic         enable,
    output logic         vblank,        // on pixel_clock

    output logic [1:0]   vga_r,
    output logic [2:0]   vga_g,
    output logic [1:0]   vga_b,
    output logic         vga_hs,
    output logic         vga_vs,

    // from the processor
    input  logic         s_axi_awvalid,
    output logic         s_axi_awready,
    input  logic [29:0]  s_axi_awaddr,
    input  logic         s_axi_wvalid,
    output logic         s_axi_wready,
    input  logic [511:0] s_axi_wdata,
    input  logic [63:0]  s_axi_wstrb,
    output logic         s_axi_bvalid,
    input  logic         s_axi_bready,
    input  logic         s_axi_arvalid,
    output logic         s_axi_arready,
    input  logic [29:0]  s_axi_araddr,
    output logic         s_axi_rvalid,
    input  logic         s_axi_rready,
    output logic [511:0] s_axi_rdata,

    // to the memory: INCR bursts of 64-byte beats
    output logic         m_axi_awvalid,
    input  logic         m_axi_awready,
    output logic [29:0]  m_axi_awaddr,
    output logic         m_axi_wvalid,
    input  logic         m_axi_wready,
    output logic [511:0] m_axi_wdata,
    output logic [63:0]  m_axi_wstrb,
    input  logic         m_axi_bvalid,
    output logic         m_axi_bready,
    output logic         m_axi_arvalid,
    input  logic         m_axi_arready,
    output logic [3:0]   m_axi_arid,
    output logic [29:0]  m_axi_araddr,
    output logic [7:0]   m_axi_arlen,
    input  logic         m_axi_rvalid,
    output logic         m_axi_rready,
    input  logic [3:0]   m_axi_rid,
    input  logic         m_axi_rlast,
    input  logic [511:0] m_axi_rdata
);
    localparam int FRAME_WORDS = H_ACTIVE * V_ACTIVE * 3 / 64;
    localparam int BURST_WORDS = 16;
    localparam int FRAME_BURSTS = FRAME_WORDS / BURST_WORDS;
    localparam int DEPTH_BITS = 7;

    // ---- the clear: one write at a time ----

    logic [$clog2(FRAME_WORDS+1)-1:0] clear_word;
    logic address_sent, data_sent;
    logic clearing;
    assign clearing = !clear_done;

    assign m_axi_awvalid = clearing ? !reset && !address_sent : s_axi_awvalid;
    assign m_axi_awaddr  = clearing ? BASE + 30'({clear_word, 6'd0}) : s_axi_awaddr;
    assign m_axi_wvalid  = clearing ? !reset && !data_sent : s_axi_wvalid;
    assign m_axi_wdata   = clearing ? '0 : s_axi_wdata;
    assign m_axi_wstrb   = clearing ? '1 : s_axi_wstrb;
    assign m_axi_bready  = clearing ? address_sent && data_sent : s_axi_bready;
    assign s_axi_awready = !clearing && m_axi_awready;
    assign s_axi_wready  = !clearing && m_axi_wready;
    assign s_axi_bvalid  = !clearing && m_axi_bvalid;

    always_ff @(posedge clock) begin
        if (reset) begin
            clear_done <= 1'b0;
            clear_word <= '0;
            address_sent <= 1'b0;
            data_sent <= 1'b0;
        end else if (clearing) begin
            if (m_axi_awvalid && m_axi_awready) address_sent <= 1'b1;
            if (m_axi_wvalid && m_axi_wready) data_sent <= 1'b1;
            if (m_axi_bvalid && m_axi_bready) begin
                address_sent <= 1'b0;
                data_sent <= 1'b0;
                clear_word <= clear_word + 1'b1;
                if (int'(clear_word) == FRAME_WORDS - 1) clear_done <= 1'b1;
            end
        end
    end

    // ---- fetching frames: one burst at a time ----

    logic stop_toggle, start_toggle;
    (* ASYNC_REG = "TRUE" *) logic stop_sync1, stop_sync2, start_sync1, start_sync2;
    logic stop_seen, start_seen, stop, start;
    assign stop  = stop_sync2 != stop_seen;
    assign start = start_sync2 != start_seen;

    logic [$clog2(FRAME_BURSTS+1)-1:0] bursts_left;
    logic [29:0] fetch_address;
    logic start_waiting;            // for the last burst of the frame before
    logic video_arvalid, video_busy;
    logic [DEPTH_BITS:0] fifo_free;

    logic video_accepted, video_beat;
    assign video_beat = m_axi_rvalid && m_axi_rid == 4'd1;

    always_ff @(posedge clock) begin
        stop_sync1 <= stop_toggle;
        stop_sync2 <= stop_sync1;
        start_sync1 <= start_toggle;
        start_sync2 <= start_sync1;
        stop_seen <= stop_sync2;
        start_seen <= start_sync2;

        if (video_accepted) video_arvalid <= 1'b0;
        if (video_beat && m_axi_rlast) video_busy <= 1'b0;

        if (start) start_waiting <= 1'b1;

        if (start_waiting && !video_busy) begin
            start_waiting <= 1'b0;
            fetch_address <= BASE;
            bursts_left <= ($bits(bursts_left))'(FRAME_BURSTS);
        end else if (!video_busy && bursts_left != '0 && !stop && int'(fifo_free) >= BURST_WORDS) begin
            video_arvalid <= 1'b1;
            video_busy <= 1'b1;
        end
        if (video_accepted) begin
            fetch_address <= fetch_address + 30'(BURST_WORDS * 64);
            if (bursts_left != '0) bursts_left <= bursts_left - 1'b1;
        end
        if (stop) bursts_left <= '0;

        if (reset) begin
            bursts_left <= '0;
            start_waiting <= 1'b0;
            video_arvalid <= 1'b0;
            video_busy <= 1'b0;
        end
    end

    // ---- sharing the read channels ----

    // once a request is offered it stays until accepted
    logic held, held_video, grant_video;
    assign grant_video = held ? held_video : video_arvalid;

    assign m_axi_arvalid = grant_video ? video_arvalid : s_axi_arvalid;
    assign m_axi_araddr  = grant_video ? fetch_address : s_axi_araddr;
    assign m_axi_arid    = 4'(grant_video);
    assign m_axi_arlen   = grant_video ? 8'(BURST_WORDS - 1) : 8'd0;
    assign s_axi_arready = !grant_video && m_axi_arready;
    assign video_accepted = grant_video && video_arvalid && m_axi_arready;

    always_ff @(posedge clock) begin
        held <= !reset && m_axi_arvalid && !m_axi_arready;
        held_video <= grant_video;
    end

    // the FIFO has room for every beat of a burst before it is asked for
    assign s_axi_rvalid = m_axi_rvalid && m_axi_rid == 4'd0;
    assign s_axi_rdata  = m_axi_rdata;
    assign m_axi_rready = m_axi_rid == 4'd1 || s_axi_rready;

    // ---- the pixel clock ----

    logic reset_q = 1'b1;
    always_ff @(posedge clock) reset_q <= reset || !pixel_locked;

    (* ASYNC_REG = "TRUE" *) logic [2:0] pixel_reset_shift = '1;
    logic pixel_reset;
    assign pixel_reset = pixel_reset_shift[2];
    always_ff @(posedge pixel_clock) pixel_reset_shift <= {pixel_reset_shift[1:0], reset_q};

    logic word_valid, word_pop;
    logic [511:0] word;

    async_fifo #(.WIDTH(512), .DEPTH_BITS(DEPTH_BITS)) fifo (
        .write_clock(clock),
        .write_reset(reset_q),
        .write(video_beat),
        .write_data(m_axi_rdata),
        .write_free(fifo_free),
        .read_clock(pixel_clock),
        .read_reset(pixel_reset),
        .read_valid(word_valid),
        .read_data(word),
        .read_pop(word_pop)
    );

    vga #(
        .H_ACTIVE(H_ACTIVE), .H_FRONT(H_FRONT), .H_SYNC(H_SYNC), .H_BACK(H_BACK),
        .V_ACTIVE(V_ACTIVE), .V_FRONT(V_FRONT), .V_SYNC(V_SYNC), .V_BACK(V_BACK),
        .DRAIN_LINES(DRAIN_LINES)
    ) timing (
        .clock(pixel_clock),
        .reset(pixel_reset),
        .enable(enable),
        .word_valid(word_valid),
        .word(word),
        .word_pop(word_pop),
        .vblank(vblank),
        .stop_toggle(stop_toggle),
        .start_toggle(start_toggle),
        .vga_r(vga_r),
        .vga_g(vga_g),
        .vga_b(vga_b),
        .vga_hs(vga_hs),
        .vga_vs(vga_vs)
    );
endmodule
