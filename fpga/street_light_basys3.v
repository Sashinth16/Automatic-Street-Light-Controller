`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// street_light_basys3.v
// Board demo for the Digilent Basys 3. The 8 slide switches stand in for the
// LDR's ADC reading, LED0 is the street lamp.
//
//   sw[7:0]    light reading (0 = dark, 255 = bright)
//   btnC       reset
//   led[0]     lamp (PWM)
//   led[15:14] FSM state: 00 DAY, 01 NIGHT, 10 FAULT
//
// The sensor hold time is 0.5 s here (not 1 s) so the demo feels responsive.
// Blink is the default 1 Hz.
//
// Example switch settings:
//   1100_1000 (200)  bright -> DAY, lamp off
//   0011_0010 (50)   dark   -> NIGHT, lamp on
//   0101_1010 (90)   between the thresholds -> keeps whatever it was
//   0000_0101 (5)    sensor dead   -> FAULT, lamp blinks
//   1111_1010 (250)  sensor short  -> FAULT, lamp blinks
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module street_light_basys3 (
    input  wire        clk,         // 100 MHz
    input  wire        btnC,        // active-high reset button
    input  wire [7:0]  sw,
    output wire [15:0] led
);

    // synchronise the reset button and make it active low
    reg [1:0] rst_sync;
    always @(posedge clk) rst_sync <= {rst_sync[0], btnC};
    wire rst_n = ~rst_sync[1];

    wire       lamp;
    wire [1:0] state;

    top #(
        .HOLD_CYCLES (50_000_000),   // 0.5 s
        .BLINK_HALF  (50_000_000)    // 1 Hz blink
    ) u_top (
        .clk     (clk),
        .rst_n   (rst_n),
        .ldr_raw (sw),
        .pwm_out (lamp),
        .state   (state)
    );

    assign led = {state, 13'd0, lamp};

endmodule
