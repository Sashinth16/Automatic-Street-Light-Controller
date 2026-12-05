`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_pwm_gen.v
// Counts high clocks on pwm_out in each mode:
//   DAY    0 out of 2048
//   NIGHT  exactly 230 of every 256 (8 periods measured)
//   FAULT  on half: 128 of every 256, off half: 0, and the blink half-period
//          is exactly BLINK_HALF clocks
// BLINK_HALF is shrunk to 1024 for simulation.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module tb_pwm_gen;

    localparam BLINK_HALF = 1024;

    reg  clk = 1'b0;
    reg  rst_n = 1'b0;
    reg  led_on = 1'b0;
    reg  led_blink = 1'b0;
    wire pwm_out;

    always #5 clk = ~clk;

    pwm_gen #(
        .DUTY_NIGHT (230),
        .DUTY_BLINK (128),
        .BLINK_HALF (BLINK_HALF)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .led_on    (led_on),
        .led_blink (led_blink),
        .pwm_out   (pwm_out)
    );

    integer errors = 0;
    integer tests  = 0;
    integer k;
    integer w [0:5];
    time    tg1, tg2;

    // number of high clocks on pwm_out over the next n clocks
    task count_high(input integer n, output integer highs);
        integer j;
        begin
            highs = 0;
            for (j = 0; j < n; j = j + 1) begin
                @(negedge clk);
                if (pwm_out) highs = highs + 1;
            end
        end
    endtask

    task expect_range(input integer got, input integer lo, input integer hi, input [8*40-1:0] label);
        begin
            tests = tests + 1;
            if (got >= lo && got <= hi)
                $display("PASS  %0s: %0d", label, got);
            else begin
                $display("FAIL  %0s: %0d (expected %0d..%0d)", label, got, lo, hi);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_pwm_gen.vcd");
            $dumpvars(0, tb_pwm_gen);
        end
        $display("------------------------------------------------------");
        $display(" tb_pwm_gen  (BLINK_HALF = %0d)", BLINK_HALF);
        $display("------------------------------------------------------");

        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // DAY
        count_high(2048, k);
        expect_range(k, 0, 0, "DAY high clocks in 2048");

        // NIGHT: 8 full periods, any alignment gives exactly 8 x 230
        @(negedge clk) led_on = 1'b1;
        repeat (3) @(negedge clk);
        count_high(2048, k);
        expect_range(k, 1840, 1840, "NIGHT high clocks in 2048 (8 x 230)");

        // FAULT: windows of BLINK_HALF clocks should alternate ~512 / 0
        @(negedge clk) begin led_on = 1'b0; led_blink = 1'b1; end
        @(negedge clk);                       // output is registered: 1 clock late
        for (k = 0; k < 6; k = k + 1)
            count_high(BLINK_HALF, w[k]);
        expect_range(w[0], 510, 512, "FAULT on  half 1 (4 x 128)");
        expect_range(w[1],   0,   2, "FAULT off half 1");
        expect_range(w[2], 510, 512, "FAULT on  half 2");
        expect_range(w[3],   0,   2, "FAULT off half 2");
        expect_range(w[4], 510, 512, "FAULT on  half 3");
        expect_range(w[5],   0,   2, "FAULT off half 3");

        // blink half-period measured on the internal gate
        @(posedge dut.blink_gate); tg1 = $time;
        @(negedge dut.blink_gate); tg2 = $time;
        expect_range((tg2 - tg1) / 10, BLINK_HALF, BLINK_HALF, "blink half-period in clocks");

        // back to DAY: off within 2 clocks and stays off
        @(negedge clk) led_blink = 1'b0;
        repeat (2) @(negedge clk);
        count_high(1024, k);
        expect_range(k, 0, 0, "back to DAY high clocks in 1024");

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
