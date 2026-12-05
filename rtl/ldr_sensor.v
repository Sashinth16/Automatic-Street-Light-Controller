`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// ldr_sensor.v
// Turns an 8-bit light reading (0 = dark, 255 = bright sun) into two clean
// flags for the FSM: ldr_dark and sensor_fault.
//
// Two things stop a real lamp from flickering:
//
//   Hysteresis   go dark when the reading drops below DARK_ON (80),
//                but only go bright again once it reaches DARK_OFF (100).
//                Noise around one threshold can't toggle the output.
//
//   Hold time    a flag only changes after the new condition has been true
//                for HOLD_CYCLES clocks in a row. A short ADC glitch is
//                ignored. Default 100,000,000 = 1 s at 100 MHz.
//
// Fault = reading below FAULT_LOW (sensor open/dead) or above FAULT_HIGH
// (sensor shorted), with the same hold time.
//
// With HOLD_CYCLES = 1 and DARK_OFF = DARK_ON this behaves exactly like the
// first version of this module (one registered compare per flag).
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module ldr_sensor #(
    parameter DARK_ON     = 80,           // reading < DARK_ON  -> becomes dark
    parameter DARK_OFF    = 100,          // reading >= DARK_OFF -> becomes bright
    parameter FAULT_LOW   = 10,           // reading < FAULT_LOW  -> fault
    parameter FAULT_HIGH  = 245,          // reading > FAULT_HIGH -> fault
    parameter HOLD_CYCLES = 100_000_000   // clocks a change must persist
) (
    input  wire       clk,
    input  wire       rst_n,              // synchronous, active low
    input  wire [7:0] ldr_raw,            // 0 = pitch dark, 255 = bright sun
    output reg        ldr_dark,           // 1 = night
    output reg        sensor_fault        // 1 = reading out of range
);

    localparam CW = (HOLD_CYCLES > 1) ? $clog2(HOLD_CYCLES) : 1;
    localparam integer LAST = HOLD_CYCLES - 1;
    localparam [CW-1:0] CNT_LAST = LAST[CW-1:0];

    // ---- input register -----------------------------------------------------
    // Two flops on the reading. On a board the value comes from switches or an
    // ADC, not from this clock domain. Bits of a multi-bit bus can be caught
    // mid-change, but any odd sample lasts one clock and the hold time below
    // throws it away.
    reg [7:0] raw_meta, raw;
    always @(posedge clk) begin
        if (!rst_n) begin
            raw_meta <= 8'd128;
            raw      <= 8'd128;
        end else begin
            raw_meta <= ldr_raw;
            raw      <= raw_meta;
        end
    end

    // ---- what the flags want to be right now --------------------------------
    // The dark threshold depends on the current output: that's the hysteresis.
    wire dark_want  = ldr_dark ? (raw < DARK_OFF) : (raw < DARK_ON);
    wire fault_want = (raw < FAULT_LOW) || (raw > FAULT_HIGH);

    // ---- hold-time filters ---------------------------------------------------
    reg [CW-1:0] dark_cnt, fault_cnt;

    always @(posedge clk) begin
        if (!rst_n) begin
            ldr_dark     <= 1'b0;
            sensor_fault <= 1'b0;
            dark_cnt     <= 0;
            fault_cnt    <= 0;
        end else begin
            // dark flag
            if (dark_want == ldr_dark)
                dark_cnt <= 0;                    // nothing to change, restart
            else if (dark_cnt == CNT_LAST) begin
                ldr_dark <= dark_want;            // held long enough
                dark_cnt <= 0;
            end else
                dark_cnt <= dark_cnt + 1'b1;

            // fault flag
            if (fault_want == sensor_fault)
                fault_cnt <= 0;
            else if (fault_cnt == CNT_LAST) begin
                sensor_fault <= fault_want;
                fault_cnt    <= 0;
            end else
                fault_cnt <= fault_cnt + 1'b1;
        end
    end

endmodule
