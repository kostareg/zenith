`timescale 1ns / 1ps

/**
 * @brief turns the bytes of PS/2 scan code set 2, which keyboards use by default, into
 *        key events with USB HID Keyboard/Keypad usage IDs
 *
 * A key sends its code when pressed, again while held, and F0 then the code when
 * released. E0 in front selects a second table. Codes not in the tables are ignored,
 * including the extra shift codes sent around some extended keys.
 */
module scan_code_decoder (
    input  logic        clock,
    input  logic        reset,
    input  logic        byte_valid,
    input  logic [7:0]  byte_in,
    input  logic        byte_error,     // a damaged frame: forget any prefix
    output logic        event_valid,
    output logic [15:0] key_code,
    output logic        pressed,
    output logic        repeat_
);
    localparam logic [7:0] EXTENDED = 8'hE0;
    localparam logic [7:0] PAUSE    = 8'hE1;
    localparam logic [7:0] RELEASE  = 8'hF0;
    localparam logic [7:0] HID_PAUSE = 8'h48;

    logic extended, released;
    logic [2:0] pause_bytes;        // bytes of the Pause sequence still to come
    logic pause_release;
    logic [255:0] down;             // keys held, by usage ID

    // the usage ID of byte_in, or zero if it has none
    logic [7:0] usage_id;
    always_comb begin
        usage_id = 8'h00;
        if (!extended) case (byte_in)
            // letters
            8'h1C: usage_id = 8'h04;  8'h32: usage_id = 8'h05;  8'h21: usage_id = 8'h06;  8'h23: usage_id = 8'h07;
            8'h24: usage_id = 8'h08;  8'h2B: usage_id = 8'h09;  8'h34: usage_id = 8'h0A;  8'h33: usage_id = 8'h0B;
            8'h43: usage_id = 8'h0C;  8'h3B: usage_id = 8'h0D;  8'h42: usage_id = 8'h0E;  8'h4B: usage_id = 8'h0F;
            8'h3A: usage_id = 8'h10;  8'h31: usage_id = 8'h11;  8'h44: usage_id = 8'h12;  8'h4D: usage_id = 8'h13;
            8'h15: usage_id = 8'h14;  8'h2D: usage_id = 8'h15;  8'h1B: usage_id = 8'h16;  8'h2C: usage_id = 8'h17;
            8'h3C: usage_id = 8'h18;  8'h2A: usage_id = 8'h19;  8'h1D: usage_id = 8'h1A;  8'h22: usage_id = 8'h1B;
            8'h35: usage_id = 8'h1C;  8'h1A: usage_id = 8'h1D;
            // digits 1 to 9 and 0
            8'h16: usage_id = 8'h1E;  8'h1E: usage_id = 8'h1F;  8'h26: usage_id = 8'h20;  8'h25: usage_id = 8'h21;
            8'h2E: usage_id = 8'h22;  8'h36: usage_id = 8'h23;  8'h3D: usage_id = 8'h24;  8'h3E: usage_id = 8'h25;
            8'h46: usage_id = 8'h26;  8'h45: usage_id = 8'h27;
            // Enter, Escape, Backspace, Tab, Space
            8'h5A: usage_id = 8'h28;  8'h76: usage_id = 8'h29;  8'h66: usage_id = 8'h2A;  8'h0D: usage_id = 8'h2B;
            8'h29: usage_id = 8'h2C;
            // - = [ ] \ ; ' ` , . /
            8'h4E: usage_id = 8'h2D;  8'h55: usage_id = 8'h2E;  8'h54: usage_id = 8'h2F;  8'h5B: usage_id = 8'h30;
            8'h5D: usage_id = 8'h31;  8'h4C: usage_id = 8'h33;  8'h52: usage_id = 8'h34;  8'h0E: usage_id = 8'h35;
            8'h41: usage_id = 8'h36;  8'h49: usage_id = 8'h37;  8'h4A: usage_id = 8'h38;
            // Caps Lock, F1 to F12, Scroll Lock, Print Screen with Alt
            8'h58: usage_id = 8'h39;
            8'h05: usage_id = 8'h3A;  8'h06: usage_id = 8'h3B;  8'h04: usage_id = 8'h3C;  8'h0C: usage_id = 8'h3D;
            8'h03: usage_id = 8'h3E;  8'h0B: usage_id = 8'h3F;  8'h83: usage_id = 8'h40;  8'h0A: usage_id = 8'h41;
            8'h01: usage_id = 8'h42;  8'h09: usage_id = 8'h43;  8'h78: usage_id = 8'h44;  8'h07: usage_id = 8'h45;
            8'h84: usage_id = 8'h46;  8'h7E: usage_id = 8'h47;
            // keypad: Num Lock * - + 1 to 9, 0 and .
            8'h77: usage_id = 8'h53;  8'h7C: usage_id = 8'h55;  8'h7B: usage_id = 8'h56;  8'h79: usage_id = 8'h57;
            8'h69: usage_id = 8'h59;  8'h72: usage_id = 8'h5A;  8'h7A: usage_id = 8'h5B;  8'h6B: usage_id = 8'h5C;
            8'h73: usage_id = 8'h5D;  8'h74: usage_id = 8'h5E;  8'h6C: usage_id = 8'h5F;  8'h75: usage_id = 8'h60;
            8'h7D: usage_id = 8'h61;  8'h70: usage_id = 8'h62;  8'h71: usage_id = 8'h63;
            // the extra key of ISO keyboards
            8'h61: usage_id = 8'h64;
            // left Control, Shift, Alt and right Shift
            8'h14: usage_id = 8'hE0;  8'h12: usage_id = 8'hE1;  8'h11: usage_id = 8'hE2;  8'h59: usage_id = 8'hE5;
            default: ;
        endcase else case (byte_in)
            // Print Screen, Pause with Control
            8'h7C: usage_id = 8'h46;  8'h7E: usage_id = HID_PAUSE;
            // Insert, Home, Page Up, Delete, End, Page Down
            8'h70: usage_id = 8'h49;  8'h6C: usage_id = 8'h4A;  8'h7D: usage_id = 8'h4B;  8'h71: usage_id = 8'h4C;
            8'h69: usage_id = 8'h4D;  8'h7A: usage_id = 8'h4E;
            // right, left, down, up
            8'h74: usage_id = 8'h4F;  8'h6B: usage_id = 8'h50;  8'h72: usage_id = 8'h51;  8'h75: usage_id = 8'h52;
            // keypad / and Enter, Menu
            8'h4A: usage_id = 8'h54;  8'h5A: usage_id = 8'h58;  8'h2F: usage_id = 8'h65;
            // left GUI, right Control, Alt and GUI
            8'h1F: usage_id = 8'hE3;  8'h14: usage_id = 8'hE4;  8'h11: usage_id = 8'hE6;  8'h27: usage_id = 8'hE7;
            default: ;
        endcase
    end

    always_ff @(posedge clock) begin
        event_valid <= 1'b0;
        if (reset) begin
            extended <= 1'b0;
            released <= 1'b0;
            pause_bytes <= 3'd0;
            pause_release <= 1'b0;
            down <= '0;
        end else begin
            // Pause has no release code, so report one straight after the press
            pause_release <= 1'b0;
            if (pause_release) begin
                event_valid <= 1'b1;
                key_code <= 16'(HID_PAUSE);
                pressed <= 1'b0;
                repeat_ <= 1'b0;
            end

            if (byte_error) begin
                extended <= 1'b0;
                released <= 1'b0;
                pause_bytes <= 3'd0;
            end else if (byte_valid) begin
                if (pause_bytes != 3'd0) begin
                    // the rest of E1 14 77 E1 F0 14 F0 77
                    pause_bytes <= pause_bytes - 3'd1;
                    if (pause_bytes == 3'd1) begin
                        event_valid <= 1'b1;
                        key_code <= 16'(HID_PAUSE);
                        pressed <= 1'b1;
                        repeat_ <= 1'b0;
                        pause_release <= 1'b1;
                    end
                end else if (byte_in == PAUSE) begin
                    pause_bytes <= 3'd7;
                end else if (byte_in == EXTENDED) begin
                    extended <= 1'b1;
                end else if (byte_in == RELEASE) begin
                    released <= 1'b1;
                end else begin
                    extended <= 1'b0;
                    released <= 1'b0;
                    if (usage_id != 8'h00) begin
                        event_valid <= 1'b1;
                        key_code <= 16'(usage_id);
                        pressed <= !released;
                        repeat_ <= !released && down[usage_id];
                        down[usage_id] <= !released;
                    end
                end
            end
        end
    end
endmodule
