`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_ldr_sensor.v
// Thresholds, hysteresis, hold-time filter and fault range of ldr_sensor.
// HOLD_CYCLES is shrunk to 8 so the test runs in microseconds.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module tb_ldr_sensor;

    localparam HOLD = 8;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg  [7:0] ldr_raw = 8'd200;
    wire       ldr_dark, sensor_fault;

    always #5 clk = ~clk;

    ldr_sensor #(
        .DARK_ON     (80),
        .DARK_OFF    (100),
        .FAULT_LOW   (10),
        .FAULT_HIGH  (245),
        .HOLD_CYCLES (HOLD)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .ldr_raw      (ldr_raw),
        .ldr_dark     (ldr_dark),
        .sensor_fault (sensor_fault)
    );

    integer errors = 0;
    integer tests  = 0;
    integer changes, i;
    reg     prev_dark;

    // hold a value for n clocks (changes on the falling edge)
    task drive(input [7:0] v, input integer n);
        begin
            @(negedge clk) ldr_raw = v;
            repeat (n - 1) @(negedge clk);
        end
    endtask

    task check(input exp_dark, input exp_fault, input [8*40-1:0] label);
        begin
            tests = tests + 1;
            if (ldr_dark === exp_dark && sensor_fault === exp_fault)
                $display("PASS  %0s", label);
            else begin
                $display("FAIL  %0s  (dark %b exp %b, fault %b exp %b)",
                         label, ldr_dark, exp_dark, sensor_fault, exp_fault);
                errors = errors + 1;
            end
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && ldr_dark !== prev_dark) changes = changes + 1;
        prev_dark <= ldr_dark;
    end

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_ldr_sensor.vcd");
            $dumpvars(0, tb_ldr_sensor);
        end
        $display("------------------------------------------------------");
        $display(" tb_ldr_sensor  (HOLD_CYCLES = %0d)", HOLD);
        $display("------------------------------------------------------");

        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        drive(8'd200, 20);   check(0, 0, "200: bright, no fault");
        drive(8'd80,  30);   check(0, 0, "80: exactly DARK_ON is still bright");

        // short dip shorter than the hold time
        drive(8'd50, HOLD-2); drive(8'd200, 20);
        check(0, 0, "6-clock dip to 50 ignored");

        drive(8'd79, 30);    check(1, 0, "79 held: goes dark");

        // hysteresis: once dark, needs >= 100 to go bright
        drive(8'd90, 50);    check(1, 0, "90 while dark: stays dark");
        drive(8'd99, 50);    check(1, 0, "99 while dark: stays dark");
        drive(8'd100, 30);   check(0, 0, "100 held: back to bright");
        drive(8'd90, 50);    check(0, 0, "90 while bright: stays bright");

        // noisy dusk: random 76..84 for 3000 clocks, at most one change
        tests   = tests + 1;
        changes = 0;
        for (i = 0; i < 3000; i = i + 1)
            drive(8'd76 + ({$random} % 9), 1);
        if (changes <= 1)
            $display("PASS  noisy dusk 76..84 for 3000 clocks: %0d change(s)", changes);
        else begin
            $display("FAIL  noisy dusk: %0d changes", changes);
            errors = errors + 1;
        end

        // fault range and filtering
        drive(8'd150, 30);   check(0, 0, "150: settle bright");
        drive(8'd5, HOLD-2); drive(8'd150, 20);
        check(0, 0, "6-clock spike to 5 ignored");
        drive(8'd10, 30);    check(1, 0, "10: lowest valid reading, dark");
        drive(8'd9, 30);     check(1, 1, "9 held: fault (and dark)");
        drive(8'd50, 30);    check(1, 0, "50: fault clears, still dark");
        drive(8'd245, 30);   check(0, 0, "245: highest valid reading");
        drive(8'd246, 30);   check(0, 1, "246 held: fault");
        drive(8'd200, 30);   check(0, 0, "200: fault clears");

        if (errors == 0) $display("RESULT: PASS (%0d tests)", tests);
        else             $display("RESULT: FAIL (%0d of %0d tests)", errors, tests);
        $finish;
    end

    initial begin
        #1_000_000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
