`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// top.v
// Street light controller: ldr_sensor -> fsm_controller -> pwm_gen.
// All timing parameters pass through so testbenches can shrink them.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module top #(
    parameter DARK_ON     = 80,
    parameter DARK_OFF    = 100,
    parameter FAULT_LOW   = 10,
    parameter FAULT_HIGH  = 245,
    parameter HOLD_CYCLES = 100_000_000,  // 1 s at 100 MHz
    parameter DUTY_NIGHT  = 230,
    parameter DUTY_BLINK  = 128,
    parameter BLINK_HALF  = 50_000_000    // 1 Hz blink
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [7:0]  ldr_raw,
    output wire        pwm_out,
    output wire [1:0]  state
);

    wire ldr_dark;
    wire sensor_fault;
    wire led_on;
    wire led_blink;

    ldr_sensor #(
        .DARK_ON     (DARK_ON),
        .DARK_OFF    (DARK_OFF),
        .FAULT_LOW   (FAULT_LOW),
        .FAULT_HIGH  (FAULT_HIGH),
        .HOLD_CYCLES (HOLD_CYCLES)
    ) u_ldr (
        .clk          (clk),
        .rst_n        (rst_n),
        .ldr_raw      (ldr_raw),
        .ldr_dark     (ldr_dark),
        .sensor_fault (sensor_fault)
    );

    fsm_controller u_fsm (
        .clk          (clk),
        .rst_n        (rst_n),
        .ldr_dark     (ldr_dark),
        .sensor_fault (sensor_fault),
        .state        (state),
        .led_on       (led_on),
        .led_blink    (led_blink)
    );

    pwm_gen #(
        .DUTY_NIGHT (DUTY_NIGHT),
        .DUTY_BLINK (DUTY_BLINK),
        .BLINK_HALF (BLINK_HALF)
    ) u_pwm (
        .clk       (clk),
        .rst_n     (rst_n),
        .led_on    (led_on),
        .led_blink (led_blink),
        .pwm_out   (pwm_out)
    );

endmodule
