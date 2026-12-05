`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_dusk_compare.v
// Same noisy dusk fed into two copies of the controller:
//
//   u_plain     HOLD_CYCLES = 1, DARK_OFF = DARK_ON = 80
//               (no hysteresis, no hold time: how the first version worked)
//   u_filtered  default thresholds 80 / 100, HOLD_CYCLES = 64
//
// The light level falls from ~120 to ~60 over 6000 clocks with +-10 of noise,
// like an ADC reading at sunset. The plain version chatters between DAY and
// NIGHT hundreds of times. The filtered one should switch once.
//
// Run with +vcd to get the waveform used for docs/images/dusk_comparison.png.
//
// Author: Sashinth M K
// -----------------------------------------------------------------------------

module tb_dusk_compare;

    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg  [7:0] ldr_raw = 8'd200;
    wire       pwm_plain, pwm_filtered;
    wire [1:0] state_plain, state_filtered;

    always #5 clk = ~clk;

    top #(
        .DARK_ON     (80),
        .DARK_OFF    (80),
        .HOLD_CYCLES (1),
        .BLINK_HALF  (2048)
    ) u_plain (
        .clk     (clk),
        .rst_n   (rst_n),
        .ldr_raw (ldr_raw),
        .pwm_out (pwm_plain),
        .state   (state_plain)
    );

    top #(
        .HOLD_CYCLES (64),
        .BLINK_HALF  (2048)
    ) u_filtered (
        .clk     (clk),
        .rst_n   (rst_n),
        .ldr_raw (ldr_raw),
        .pwm_out (pwm_filtered),
        .state   (state_filtered)
    );

    integer i, seed;
    integer n_plain = 0, n_filtered = 0;
    reg [1:0] p_plain, p_filtered;

    always @(posedge clk) begin
        if (rst_n && state_plain    !== p_plain)    n_plain    = n_plain + 1;
        if (rst_n && state_filtered !== p_filtered) n_filtered = n_filtered + 1;
        p_plain    <= state_plain;
        p_filtered <= state_filtered;
    end

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_dusk_compare.vcd");
            $dumpvars(0, tb_dusk_compare);
        end
        $display("------------------------------------------------------");
        $display(" tb_dusk_compare  (same noisy sunset, two configurations)");
        $display("------------------------------------------------------");

        seed = 7;
        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (300) @(negedge clk);

        for (i = 0; i < 6000; i = i + 1) begin
            ldr_raw = 120 - (i / 100) + ($random(seed) % 11);
            @(negedge clk);
        end
        ldr_raw = 8'd50;
        repeat (600) @(negedge clk);

        $display("      no filter (first version) : %0d state changes", n_plain);
        $display("      hysteresis + hold time    : %0d state changes", n_filtered);

        if (n_filtered == 1 && state_filtered == 2'b01 && n_plain > 50)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

    initial begin
        #1_000_000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
