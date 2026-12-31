`timescale 1ns / 1ps

/**
 * @brief the block device: reads 512-byte sectors from an SD card in SPI mode
 *
 * The card is started after reset, and BUSY is set until that has finished. PRESENT is
 * set if it succeeded, so a card must be inserted before reset. Data CRCs are not
 * checked. See "Block Device" in docs/v0.1.0.md for the registers.
 *
 * @param SLOW_HALF   clock cycles in half an SPI clock while starting the card (at most 400 kHz)
 * @param FAST_HALF   the same once started
 * @param POWER_UP    clock cycles to wait after reset before talking to the card
 * @param START_TRIES attempts to bring the card out of its idle state
 * @param TOKEN_TRIES bytes to wait for the data of a read
 */
module sd_card
    import bus_pkg::*;
#(
    parameter int unsigned SLOW_HALF = 157,
    parameter int unsigned FAST_HALF = 5,
    parameter int unsigned POWER_UP = 125_000,
    parameter int unsigned START_TRIES = 4000,
    parameter int unsigned TOKEN_TRIES = 400_000
) (
    input  logic     clock,
    input  logic     reset,

    output logic     sd_clk,
    output logic     sd_mosi,   // the CMD line
    input  logic     sd_miso,   // DAT0
    output logic     sd_cs_n,   // DAT3

    input  bus_req_t reg_req,
    output bus_rsp_t reg_rsp,
    input  bus_req_t buffer_req,
    output bus_rsp_t buffer_rsp
);
    // ---- one byte over SPI, mode 0, most significant bit first ----

    logic fast;
    logic start;                // pulse: exchange tx_byte
    logic [7:0] tx_byte, rx_byte;
    logic done;                 // pulse: rx_byte holds the answer
    logic shifting;
    logic [2:0] bits;
    logic [31:0] timer;
    logic [7:0] tx_shift;

    (* ASYNC_REG = "TRUE" *) logic [1:0] miso_sync = '1;
    always_ff @(posedge clock) miso_sync <= {miso_sync[0], sd_miso};

    logic [31:0] half;
    assign half = fast ? 32'(FAST_HALF - 1) : 32'(SLOW_HALF - 1);
    assign sd_mosi = shifting ? tx_shift[7] : 1'b1;

    always_ff @(posedge clock) begin
        done <= 1'b0;
        if (reset) begin
            shifting <= 1'b0;
            sd_clk <= 1'b0;
        end else if (start) begin
            shifting <= 1'b1;
            tx_shift <= tx_byte;
            bits <= 3'd7;
            timer <= half;
        end else if (shifting) begin
            if (timer != '0) begin
                timer <= timer - 1'b1;
            end else begin
                timer <= half;
                sd_clk <= !sd_clk;
                if (!sd_clk) begin
                    rx_byte <= {rx_byte[6:0], miso_sync[1]};
                end else if (bits == 3'd0) begin
                    shifting <= 1'b0;
                    done <= 1'b1;
                end else begin
                    bits <= bits - 1'b1;
                    tx_shift <= {tx_shift[6:0], 1'b1};
                end
            end
        end
    end

    // ---- commands and the card ----

    typedef enum logic [3:0] {
        WAIT_POWER, WAKE,
        SELECT, SEND, RESPONSE, EXTRA, DESELECT, NEXT,
        TOKEN, DATA, CRC,
        IDLE
    } state_t;
    state_t state;

    // the command being run
    typedef enum logic [2:0] {GO_IDLE, IF_COND, APP, OP_COND, OCR, BLOCK_LENGTH, READ} command_t;
    command_t command;

    logic [31:0] wait_count;    // cycles, then tries, then bytes, depending on the state
    logic [31:0] tries;         // attempts at CMD0, then at ACMD41
    logic [9:0]  count;         // bytes of the current command, response or sector
    logic        version_2;     // answered CMD8
    logic        block_addressed;
    logic        present, error, reading;
    logic [31:0] sector;
    logic [7:0]  r1;
    logic [31:0] extra;         // the rest of an R3 or R7 response

    logic [31:0] argument;
    logic [5:0]  index;
    logic [7:0]  crc;           // only CMD0 and CMD8 need a correct one
    always_comb begin
        argument = 32'd0;
        crc = 8'h01;
        case (command)
            GO_IDLE: begin index = 6'd0; crc = 8'h95; end
            IF_COND: begin index = 6'd8; argument = 32'h1AA; crc = 8'h87; end
            APP:     index = 6'd55;
            OP_COND: begin index = 6'd41; argument = {1'b0, version_2, 30'd0}; end
            OCR:     index = 6'd58;
            BLOCK_LENGTH: begin index = 6'd16; argument = 32'd512; end
            default: begin index = 6'd17; argument = block_addressed ? sector : {sector[22:0], 9'd0}; end
        endcase
    end

    logic [7:0] command_byte;
    always_comb case (count)
        10'd0:   command_byte = 8'hFF;          // a gap before the command
        10'd1:   command_byte = {2'b01, index};
        10'd2:   command_byte = argument[31:24];
        10'd3:   command_byte = argument[23:16];
        10'd4:   command_byte = argument[15:8];
        10'd5:   command_byte = argument[7:0];
        default: command_byte = crc;
    endcase

    logic busy;
    assign busy = state != IDLE;

    logic write_command;
    assign write_command = reg_req.valid && reg_req.write && !reg_req.addr[3]
        && reg_req.strb[7:4] == 4'hF && reg_req.wdata[63:32] == 32'd1;

    // exchange a byte, then continue in the state that asked
    task automatic exchange(input logic [7:0] value);
        start <= 1'b1;
        tx_byte <= value;
    endtask

    task automatic begin_command(input command_t next);
        command <= next;
        count <= '0;
        sd_cs_n <= 1'b0;
        state <= SELECT;
    endtask

    // give up on the card, or on this read
    task automatic fail();
        // a card often misses the first CMD0
        if (command == GO_IDLE && tries != 32'd9) begin
            tries <= tries + 1'b1;
            begin_command(GO_IDLE);
        end else begin
            error <= reading;
            if (!reading) present <= 1'b0;
            reading <= 1'b0;
            sd_cs_n <= 1'b1;
            state <= IDLE;
        end
    endtask

    always_ff @(posedge clock) begin
        start <= 1'b0;
        if (reset) begin
            state <= WAIT_POWER;
            wait_count <= POWER_UP;
            sd_cs_n <= 1'b1;
            fast <= 1'b0;
            present <= 1'b0;
            error <= 1'b0;
            reading <= 1'b0;
            sector <= '0;
        end else begin
            if (!busy && reg_req.valid && reg_req.write && !reg_req.addr[3] && reg_req.strb[3:0] == 4'hF)
                sector <= reg_req.wdata[31:0];

            case (state)
                // at least 74 clocks with the card deselected put it in its native mode
                WAIT_POWER: if (wait_count != '0) begin
                    wait_count <= wait_count - 1'b1;
                end else begin
                    count <= '0;
                    state <= WAKE;
                    exchange(8'hFF);
                end
                WAKE: if (done) begin
                    if (count == 10'd9) begin
                        tries <= '0;
                        begin_command(GO_IDLE);
                    end else begin
                        count <= count + 1'b1;
                        exchange(8'hFF);
                    end
                end

                SELECT: begin
                    exchange(command_byte);
                    state <= SEND;
                end
                SEND: if (done) begin
                    if (count == 10'd6) begin
                        wait_count <= '0;
                        state <= RESPONSE;
                        exchange(8'hFF);
                    end else begin
                        count <= count + 1'b1;
                        state <= SELECT;
                    end
                end
                // R1 is the first byte with the top bit clear
                RESPONSE: if (done) begin
                    if (rx_byte[7]) begin
                        if (wait_count == 32'd16) fail();
                        else begin
                            wait_count <= wait_count + 1'b1;
                            exchange(8'hFF);
                        end
                    end else begin
                        r1 <= rx_byte;
                        count <= '0;
                        if (command == IF_COND || command == OCR) begin
                            state <= EXTRA;
                            exchange(8'hFF);
                        end else if (command == READ && rx_byte == 8'h00) begin
                            wait_count <= '0;
                            state <= TOKEN;
                            exchange(8'hFF);
                        end else begin
                            state <= DESELECT;
                        end
                    end
                end
                EXTRA: if (done) begin
                    extra <= {extra[23:0], rx_byte};
                    if (count == 10'd3) state <= DESELECT;
                    else begin
                        count <= count + 1'b1;
                        exchange(8'hFF);
                    end
                end
                // eight clocks after releasing the card let it finish
                DESELECT: begin
                    sd_cs_n <= 1'b1;
                    exchange(8'hFF);
                    state <= NEXT;
                end
                NEXT: if (done) begin
                    case (command)
                        GO_IDLE: if (r1 == 8'h01) begin
                            tries <= '0;
                            begin_command(IF_COND);
                        end else fail();
                        // old cards reject CMD8
                        IF_COND: begin
                            version_2 <= !r1[2];
                            if (!r1[2] && extra[11:0] != 12'h1AA) fail();
                            else begin_command(APP);
                        end
                        APP: if (r1[7:1] == 7'd0) begin_command(OP_COND); else fail();
                        OP_COND: if (r1 == 8'h00) begin
                            begin_command(OCR);
                        end else if (r1 == 8'h01 && tries != START_TRIES) begin
                            tries <= tries + 1'b1;
                            begin_command(APP);
                        end else fail();
                        // high capacity cards address blocks, the others bytes
                        OCR: if (r1 != 8'h00) fail();
                        else if (version_2 && extra[30]) begin
                            block_addressed <= 1'b1;
                            present <= 1'b1;
                            fast <= 1'b1;
                            state <= IDLE;
                        end else begin
                            block_addressed <= 1'b0;
                            begin_command(BLOCK_LENGTH);
                        end
                        BLOCK_LENGTH: if (r1 == 8'h00) begin
                            present <= 1'b1;
                            fast <= 1'b1;
                            state <= IDLE;
                        end else fail();
                        // a read that was refused, or one that has finished
                        default: if (r1 == 8'h00) begin
                            reading <= 1'b0;
                            state <= IDLE;
                        end else fail();
                    endcase
                end

                TOKEN: if (done) begin
                    if (rx_byte == 8'hFE) begin
                        count <= '0;
                        state <= DATA;
                        exchange(8'hFF);
                    end else if (rx_byte != 8'hFF || wait_count == TOKEN_TRIES) begin
                        fail();
                    end else begin
                        wait_count <= wait_count + 1'b1;
                        exchange(8'hFF);
                    end
                end
                DATA: if (done) begin
                    if (count == 10'd511) begin
                        count <= '0;
                        state <= CRC;
                    end else begin
                        count <= count + 1'b1;
                    end
                    exchange(8'hFF);
                end
                CRC: if (done) begin
                    if (count == 10'd1) state <= DESELECT;
                    else begin
                        count <= count + 1'b1;
                        exchange(8'hFF);
                    end
                end

                IDLE: if (write_command) begin
                    error <= !present;
                    if (present) begin
                        reading <= 1'b1;
                        begin_command(READ);
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

    // ---- the sector buffer and the registers ----

    logic [63:0] buffer [0:63];
    logic store;
    assign store = state == DATA && done;

    always_ff @(posedge clock) begin
        for (int lane = 0; lane < 8; lane++)
            if (store && count[2:0] == 3'(lane)) buffer[count[8:3]][8 * lane +: 8] <= rx_byte;
        buffer_rsp.rdata <= buffer[buffer_req.addr[8:3]];
    end

    assign buffer_rsp.ready = 1'b1;
    assign reg_rsp.ready = 1'b1;

    always_ff @(posedge clock) begin
        buffer_rsp.valid <= !reset && buffer_req.valid;
        reg_rsp.valid <= !reset && reg_req.valid;
        reg_rsp.rdata <= reg_req.addr[3] ? {61'd0, present, error, busy} : {32'd0, sector};
    end
endmodule
