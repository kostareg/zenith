`timescale 1ns / 1ps

module muldiv_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    logic mul_start = 1'b0, div_start = 1'b0;
    logic [63:0] a = 64'd0, b = 64'd0;
    logic mul_done, div_done, by_zero;
    logic [63:0] product, quotient;
    int failures = 0;

    localparam logic [63:0] INT64_MIN = 64'h8000_0000_0000_0000;

    multiplier mul (.clock, .reset, .start(mul_start), .a, .b, .done(mul_done), .product);
    divider div (.clock, .reset, .start(div_start), .dividend(a), .divisor(b),
        .done(div_done), .by_zero, .quotient);

    task automatic check_mul(input logic [63:0] x, input logic [63:0] y, input logic [63:0] expected);
        int cycles;
        @(negedge clock);
        a = x;
        b = y;
        mul_start = 1'b1;
        @(negedge clock);
        mul_start = 1'b0;
        a = 'x;     // operands only need to be held for the start cycle
        b = 'x;
        for (cycles = 0; !mul_done && cycles < 20; cycles++)
            @(negedge clock);
        if (!mul_done) $fatal(1, "multiply never finished");
        if (product !== expected) begin
            $error("0x%016h * 0x%016h: expected=0x%016h actual=0x%016h", x, y, expected, product);
            failures++;
        end
    endtask

    task automatic check_div(input logic [63:0] x, input logic [63:0] y, input logic [63:0] expected);
        int cycles;
        @(negedge clock);
        a = x;
        b = y;
        div_start = 1'b1;
        @(negedge clock);
        div_start = 1'b0;
        a = 'x;
        b = 'x;
        for (cycles = 0; !div_done && cycles < 100; cycles++)
            @(negedge clock);
        if (!div_done) $fatal(1, "divide never finished");
        if (by_zero !== (y == 64'd0)) begin
            $error("0x%016h / 0x%016h: by_zero=%0b", x, y, by_zero);
            failures++;
        end else if (y != 64'd0 && quotient !== expected) begin
            $error("0x%016h / 0x%016h: expected=0x%016h actual=0x%016h", x, y, expected, quotient);
            failures++;
        end
    endtask

    function automatic logic [63:0] reference_quotient(input logic [63:0] x, input logic [63:0] y);
        // the host's division traps on this overflow, and on zero
        if (y == 64'd0) return 64'd0;
        if (x == INT64_MIN && y == '1) return INT64_MIN;
        return $signed(x) / $signed(y);
    endfunction

    function automatic logic [63:0] random_operand();
        case ($urandom_range(0, 5))
            0:       return 64'($urandom_range(0, 9));
            1:       return -64'($urandom_range(0, 9));
            2:       return INT64_MIN;
            3:       return 64'h7FFF_FFFF_FFFF_FFFF;
            4:       return {32'd0, $urandom()};
            default: return {$urandom(), $urandom()};
        endcase
    endfunction

    initial begin
        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;

        check_mul(64'd6, 64'd7, 64'd42);
        check_mul(64'd12345, 64'd0, 64'd0);
        check_mul(-64'sd4, 64'd3, -64'sd12);

        check_div(64'd42, 64'd7, 64'd6);
        check_div(-64'sd39, 64'd5, -64'sd7);
        check_div(64'd45, -64'sd9, -64'sd5);
        check_div(-64'sd45, -64'sd9, 64'd5);
        check_div(INT64_MIN, -64'sd1, INT64_MIN);
        check_div(INT64_MIN, 64'd1, INT64_MIN);
        check_div(INT64_MIN, INT64_MIN, 64'd1);
        check_div(64'd5, 64'd0, 64'd0);
        check_div(64'd7, 64'd2, 64'd3);     // after a divide by zero

        for (int i = 0; i < 2000; i++) begin
            logic [63:0] x, y;
            x = random_operand();
            y = random_operand();
            check_mul(x, y, x * y);
            check_div(x, y, reference_quotient(x, y));
        end

        if (failures == 0)
            $display("All multiply/divide tests passed.");
        else
            $fatal(1, "%0d multiply/divide test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
