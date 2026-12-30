`timescale 1ns / 1ps

// every testbench at once, as the Vivado simulation top
module main_tb;

    arithmetic_logic_unit_tb #(
        .finish_on_done(1'b0)
    ) alu_tests();

    muldiv_tb #(
        .finish_on_done(1'b0)
    ) muldiv_tests();

    load_store_tb #(
        .finish_on_done(1'b0)
    ) load_store_tests();

    keyboard_tb #(
        .finish_on_done(1'b0)
    ) keyboard_tests();

    uart_tb #(
        .finish_on_done(1'b0)
    ) uart_tests();

    axi_bridge_tb #(
        .finish_on_done(1'b0)
    ) axi_bridge_tests();

    control_flow_tb #(
        .finish_on_done(1'b0)
    ) control_tests();

    cpu_tb #(
        .finish_on_done(1'b0)
    ) cpu_tests();

    soc_tb #(
        .finish_on_done(1'b0)
    ) soc_tests();

    initial begin
        #10000000;
        $finish;
    end

endmodule
