`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_top.v
// Whole controller from light reading to lamp output. Hold time and blink
// period are shrunk (HOLD_CYCLES = 16, BLINK_HALF = 2048).
//
// Night cycle:
//   bright -> dusk with noisy readings -> night -> one-clock ADC glitch ->
//   sensor dies -> sensor recovers in the dark -> sunrise -> sensor shorts ->
//   sensor recovers in daylight
// Each step checks the FSM state and what the lamp is doing.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module tb_top;

    localparam HOLD  = 16;
    localparam BLINK = 2048;
    localparam DAY = 2'b00, NIGHT = 2'b01, FAULT = 2'b10;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg  [7:0] ldr_raw = 8'd200;
    wire       pwm_out;
    wire [1:0] state;

    always #5 clk = ~clk;

    top #(
        .HOLD_CYCLES (HOLD),
        .BLINK_HALF  (BLINK)
    ) dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .ldr_raw (ldr_raw),
        .pwm_out (pwm_out),
        .state   (state)
    );

    integer errors = 0;
    integer tests  = 0;
    integer changes, i, highs;
    reg [1:0] prev_state;

    always @(posedge clk) begin
        if (rst_n && state !== prev_state) changes = changes + 1;
        prev_state <= state;
    end

    task drive(input [7:0] v, input integer n);
        begin
            @(negedge clk) ldr_raw = v;
            repeat (n - 1) @(negedge clk);
        end
    endtask

    task count_high(input integer n, output integer h);
        integer j;
        begin
            h = 0;
            for (j = 0; j < n; j = j + 1) begin
                @(negedge clk);
                if (pwm_out) h = h + 1;
            end
        end
    endtask

    task expect_state(input [1:0] s, input [8*44-1:0] label);
        begin
            tests = tests + 1;
            if (state === s)
                $display("PASS  %0s", label);
            else begin
                $display("FAIL  %0s  (state %b, expected %b)", label, state, s);
                errors = errors + 1;
            end
        end
    endtask

    task expect_count(input integer got, input integer lo, input integer hi, input [8*44-1:0] label);
        begin
            tests = tests + 1;
            if (got >= lo && got <= hi)
                $display("PASS  %0s (%0d)", label, got);
            else begin
                $display("FAIL  %0s: %0d, expected %0d..%0d", label, got, lo, hi);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_top.vcd");
            $dumpvars(0, tb_top);
        end
        $display("------------------------------------------------------");
        $display(" tb_top  (HOLD_CYCLES = %0d, BLINK_HALF = %0d)", HOLD, BLINK);
        $display("------------------------------------------------------");

        repeat (5) @(negedge clk);
        rst_n = 1'b1;

        // day
        drive(8'd200, 60);
        expect_state(DAY, "daylight (200): DAY");
        count_high(1024, highs);
        expect_count(highs, 0, 0, "lamp off in DAY, high clocks");

        // dusk: readings wander 72..92 for 4000 clocks
        changes = 0;
        for (i = 0; i < 4000; i = i + 1)
            drive(8'd72 + ({$random} % 21), 1);
        expect_count(changes, 0, 1, "noisy dusk 72..92: state changes");

        // night
        drive(8'd50, 60);
        expect_state(NIGHT, "dark (50): NIGHT");
        count_high(2048, highs);
        expect_count(highs, 1840, 1840, "lamp at 230/256 in NIGHT, high clocks");

        // a single bad ADC sample must not reach the FSM
        changes = 0;
        drive(8'd3, 1);
        drive(8'd50, 60);
        expect_count(changes, 0, 0, "1-clock glitch to 3: state changes");

        // sensor dies at night
        drive(8'd5, 60);
        expect_state(FAULT, "sensor dead (5): FAULT");
        count_high(BLINK, highs);
        expect_count(highs, 1000, 1024, "FAULT on half, high clocks");
        count_high(BLINK, highs);
        expect_count(highs, 0, 24, "FAULT off half, high clocks");

        // sensor comes back, still dark
        drive(8'd50, 1200);
        expect_state(NIGHT, "sensor back, still dark: NIGHT");

        // sunrise passes through the hysteresis band
        drive(8'd95, 1200);
        expect_state(NIGHT, "95 (inside 80..100 band): still NIGHT");
        drive(8'd200, 1200);
        expect_state(DAY, "sunrise (200): DAY");

        // sensor shorts in daylight
        drive(8'd250, 1200);
        expect_state(FAULT, "sensor shorted (250): FAULT");
        drive(8'd200, 1200);
        expect_state(DAY, "sensor back, bright: DAY");

        if (errors == 0) $display("RESULT: PASS (%0d tests)", tests);
        else             $display("RESULT: FAIL (%0d of %0d tests)", errors, tests);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
