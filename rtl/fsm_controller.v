`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// fsm_controller.v
// 3-state Moore FSM for the street light.
//
//   DAY   (00)  lamp off
//   NIGHT (01)  lamp on        (led_on = 1)
//   FAULT (10)  lamp blinking  (led_blink = 1)
//
// sensor_fault has priority over ldr_dark in every state. When the fault
// clears, the FSM goes straight to DAY or NIGHT depending on ldr_dark.
// Outputs depend only on the state (Moore).
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module fsm_controller (
    input  wire        clk,
    input  wire        rst_n,          // synchronous, active low -> DAY
    input  wire        ldr_dark,
    input  wire        sensor_fault,
    output reg  [1:0]  state,
    output reg         led_on,
    output reg         led_blink
);

    localparam DAY   = 2'b00;
    localparam NIGHT = 2'b01;
    localparam FAULT = 2'b10;

    reg [1:0] next_state;

    // state register
    always @(posedge clk) begin
        if (!rst_n)
            state <= DAY;
        else
            state <= next_state;
    end

    // next-state logic
    always @(*) begin
        next_state = state;
        case (state)
            DAY: begin
                if (sensor_fault)       next_state = FAULT;
                else if (ldr_dark)      next_state = NIGHT;
            end
            NIGHT: begin
                if (sensor_fault)       next_state = FAULT;
                else if (!ldr_dark)     next_state = DAY;
            end
            FAULT: begin
                if (!sensor_fault)
                    next_state = ldr_dark ? NIGHT : DAY;
            end
            default: next_state = DAY;      // 2'b11 is never used
        endcase
    end

    // output logic (Moore: state only)
    always @(*) begin
        led_on    = 1'b0;
        led_blink = 1'b0;
        case (state)
            NIGHT:   led_on    = 1'b1;
            FAULT:   led_blink = 1'b1;
            default: ;
        endcase
    end

endmodule
