`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pwm_gen.v
// LED drive for the street light.
//
//   DAY    off
//   NIGHT  PWM at DUTY_NIGHT/256 (230/256 = 89.8%)
//   FAULT  blinks: BLINK_HALF clocks on, BLINK_HALF clocks off.
//          During the on half the LED runs at DUTY_BLINK/256 (50%).
//
// PWM: 8-bit counter, 100 MHz / 256 = 390.6 kHz.
// Blink: default BLINK_HALF = 50,000,000 -> 0.5 s on, 0.5 s off = 1 Hz.
// The blink always starts with an on half when FAULT begins.
//
// pwm_out is registered, so the pin never sees a combinational glitch.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module pwm_gen #(
    parameter DUTY_NIGHT = 230,           // out of 256
    parameter DUTY_BLINK = 128,           // out of 256
    parameter BLINK_HALF = 50_000_000     // clocks per on/off half of a blink
) (
    input  wire clk,
    input  wire rst_n,
    input  wire led_on,                   // from FSM: NIGHT
    input  wire led_blink,                // from FSM: FAULT
    output reg  pwm_out                   // to the LED driver
);

    localparam BW = (BLINK_HALF > 1) ? $clog2(BLINK_HALF) : 1;
    localparam integer LAST = BLINK_HALF - 1;
    localparam [BW-1:0] BLINK_LAST = LAST[BW-1:0];

    reg [7:0]    pwm_counter;
    reg [BW-1:0] blink_counter;
    reg          blink_gate;              // 1 = on half of the blink

    // free-running PWM counter
    always @(posedge clk) begin
        if (!rst_n)
            pwm_counter <= 8'd0;
        else
            pwm_counter <= pwm_counter + 1'b1;
    end

    // blink timer, only runs in FAULT
    always @(posedge clk) begin
        if (!rst_n || !led_blink) begin
            blink_counter <= 0;
            blink_gate    <= 1'b1;        // first half is on
        end else if (blink_counter == BLINK_LAST) begin
            blink_counter <= 0;
            blink_gate    <= ~blink_gate;
        end else begin
            blink_counter <= blink_counter + 1'b1;
        end
    end

    // registered output
    always @(posedge clk) begin
        if (!rst_n)
            pwm_out <= 1'b0;
        else if (led_on)
            pwm_out <= (pwm_counter < DUTY_NIGHT);
        else if (led_blink)
            pwm_out <= blink_gate && (pwm_counter < DUTY_BLINK);
        else
            pwm_out <= 1'b0;
    end

endmodule
