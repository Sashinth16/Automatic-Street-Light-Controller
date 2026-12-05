`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_fsm_controller.v
// Compares the FSM against a reference model every clock:
//   1. a directed sequence that takes every one of the 6 transitions
//   2. 5000 clocks of random ldr_dark / sensor_fault
// Also checks the Moore outputs in every state and that all 6 transitions
// were actually seen.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module tb_fsm_controller;

    localparam DAY = 2'b00, NIGHT = 2'b01, FAULT = 2'b10;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg        ldr_dark = 1'b0;
    reg        sensor_fault = 1'b0;
    wire [1:0] state;
    wire       led_on, led_blink;

    always #5 clk = ~clk;

    fsm_controller dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .ldr_dark     (ldr_dark),
        .sensor_fault (sensor_fault),
        .state        (state),
        .led_on       (led_on),
        .led_blink    (led_blink)
    );

    // ---- reference model ---------------------------------------------------
    reg [1:0] model;
    function [1:0] next_of(input [1:0] s, input dark, input fault);
        begin
            if (fault)     next_of = FAULT;
            else if (dark) next_of = NIGHT;
            else           next_of = DAY;
            // note: from any state the result only depends on the inputs,
            // and DAY/NIGHT without fault simply follow ldr_dark
        end
    endfunction

    integer errors = 0;
    integer cycles = 0;
    integer seen_dn = 0, seen_df = 0, seen_nd = 0, seen_nf = 0, seen_fd = 0, seen_fn = 0;
    integer i;

    always @(posedge clk) begin
        if (!rst_n)
            model <= DAY;
        else begin
            model <= next_of(model, ldr_dark, sensor_fault);
            case ({model, next_of(model, ldr_dark, sensor_fault)})
                {DAY,   NIGHT}: seen_dn = seen_dn + 1;
                {DAY,   FAULT}: seen_df = seen_df + 1;
                {NIGHT, DAY  }: seen_nd = seen_nd + 1;
                {NIGHT, FAULT}: seen_nf = seen_nf + 1;
                {FAULT, DAY  }: seen_fd = seen_fd + 1;
                {FAULT, NIGHT}: seen_fn = seen_fn + 1;
                default: ;
            endcase
        end
    end

    // compare after every edge
    always @(negedge clk) begin
        if (rst_n) begin
            cycles = cycles + 1;
            if (state !== model ||
                led_on    !== (model == NIGHT) ||
                led_blink !== (model == FAULT)) begin
                if (errors < 10)
                    $display("FAIL  t=%0t state %b model %b led_on %b led_blink %b",
                             $time, state, model, led_on, led_blink);
                errors = errors + 1;
            end
        end
    end

    task step(input dark, input fault, input integer n);
        begin
            @(negedge clk);
            ldr_dark = dark; sensor_fault = fault;
            repeat (n - 1) @(negedge clk);
        end
    endtask

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_fsm_controller.vcd");
            $dumpvars(0, tb_fsm_controller);
        end
        $display("------------------------------------------------------");
        $display(" tb_fsm_controller");
        $display("------------------------------------------------------");

        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // directed: every transition once
        step(0, 0, 4);   // DAY
        step(1, 0, 4);   // DAY   -> NIGHT
        step(1, 1, 4);   // NIGHT -> FAULT
        step(1, 0, 4);   // FAULT -> NIGHT
        step(0, 0, 4);   // NIGHT -> DAY
        step(0, 1, 4);   // DAY   -> FAULT
        step(0, 0, 4);   // FAULT -> DAY
        step(1, 1, 4);   // DAY   -> FAULT with both inputs high (fault wins)
        step(0, 0, 4);

        // random
        for (i = 0; i < 5000; i = i + 1)
            step($random, $random, 1);

        // reset in the middle of NIGHT goes back to DAY
        step(1, 0, 4);
        @(negedge clk) rst_n = 1'b0;
        @(negedge clk);
        if (state !== DAY) begin
            $display("FAIL  reset did not return to DAY");
            errors = errors + 1;
        end
        rst_n = 1'b1;

        $display("      transitions seen: D->N %0d  D->F %0d  N->D %0d  N->F %0d  F->D %0d  F->N %0d",
                 seen_dn, seen_df, seen_nd, seen_nf, seen_fd, seen_fn);
        if (!(seen_dn && seen_df && seen_nd && seen_nf && seen_fd && seen_fn)) begin
            $display("FAIL  not every transition was exercised");
            errors = errors + 1;
        end

        if (errors == 0) $display("RESULT: PASS (%0d clocks checked against the model)", cycles);
        else             $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #1_000_000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
