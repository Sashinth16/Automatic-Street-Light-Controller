# Design notes

Why the design looks the way it does, and what changed from the first version.

## Numbers

| Quantity | Value |
|---|---|
| Clock | 100 MHz, 10 ns |
| PWM period | 256 clocks = 2.56 us, 390.6 kHz |
| NIGHT duty | 230 / 256 = 89.8% |
| Hold time (default) | 100,000,000 clocks = 1 s, 27-bit counter |
| Blink (default) | 50,000,000 clocks on, 50,000,000 off = 1 Hz |
| Dark band | below 80 to go dark, 100 or more to go bright |
| Valid sensor range | 10 to 245 |

## Hysteresis

With one threshold, a reading that sits around 80 crosses it in both directions all the time, because ADC readings always carry a little noise. Every crossing changes the state, and the lamp flickers.

With two thresholds, the one in use depends on where you are:

```
bright state:  go dark   when reading <  80
dark state:    go bright when reading >= 100
```

To flip back, the reading now has to move 20 counts the other way, which is far more than normal noise. In the code it's one line:

```verilog
wire dark_want = ldr_dark ? (raw < DARK_OFF) : (raw < DARK_ON);
```

The output feeds back into its own threshold. That feedback is what makes it hysteresis rather than just a different threshold.

## Hold time

Hysteresis handles slow noise around a threshold. It doesn't handle a single large spike, like a bad ADC conversion, a car's headlights or a bird. The hold counter does: the flag only changes once the new condition has been true for `HOLD_CYCLES` clocks in a row, and any clock that disagrees resets the count.

1 s is a reasonable default for a demo. A real street light would use tens of seconds to minutes, which is just a bigger parameter (a 32-bit counter covers about 43 s at 100 MHz).

The same filter is used for the fault flag, so a single out-of-range sample doesn't make the lamp blink.

## The FSM has no memory of its own

While writing the reference model for `tb_fsm_controller` I noticed that the next state never depends on the current state:

```
sensor_fault = 1               -> FAULT
sensor_fault = 0, ldr_dark = 1 -> NIGHT
sensor_fault = 0, ldr_dark = 0 -> DAY
```

That holds from every state. So the FSM is really a registered decoder of the two flags. That's not wrong: it's simple, and the priority (fault over dark) is explicit and easy to check. But it means all the real "memory" of the system lives in `ldr_sensor`: the hysteresis and the hold counters. If I had put hysteresis into the FSM instead (say, NIGHT only leaves on a "bright" flag with a different threshold), the FSM would need more inputs, and the sensor logic would be split across two modules.

## Why Moore

The lamp output depends only on the state register. An input changing mid-cycle can't make it glitch, and every output value can be checked from the state alone. The cost is one clock of latency, which doesn't matter for a light that changes once an evening.

## Why the PWM output is registered

In the first version `pwm_out` came straight from combinational logic (counter compare, gated by the FSM outputs). Different paths through that logic can settle at different times and produce a nanosecond-wide spike on the pin. An LED wouldn't notice, but a MOSFET gate driver or anything counting edges might. A flip-flop on the output removes it, at the cost of one clock of delay.

## What the first version got wrong

**Blink rate.** The comment in `pwm_gen.v` said:

```verilog
// Blink divider: toggles every 2^23 clocks = ~12Hz at 100MHz
localparam BLINK_DIV = 4;
...
blink_gate <= blink_counter[BLINK_DIV];
```

`blink_counter[4]` toggles every 2^4 = 16 clocks, so the gate period was 32 clocks = 320 ns. That's 3.1 MHz, eight times faster than the PWM period (2.56 us). It looked like blinking in a zoomed-in simulation, but on a real LED it would just be a dim, steady light. I probably shrank it to make the simulation short and never changed it back. Now `BLINK_HALF` is a parameter with a real default (0.5 s), and the testbenches pass a small value instead.

**Flicker and glitches.** Covered above. Measured on the original RTL:

| Test | First version |
|---|---|
| Light reading wandering 78 to 82 for 10 us | 474 state changes |
| Same noisy sunset as `tb_dusk_compare` | 675 state changes |
| One 10 ns reading of 5 at night | FAULT for 1 clock |

**Testbenches that didn't check anything.** The original testbenches set inputs and waited. Everything in the old README's results tables came from looking at waveforms by eye. That's how a 3 MHz "blink" passed as correct. Every testbench now measures outputs and fails if they're wrong.

## Things I would add next

- Run it on a Basys 3 and record the LED behaviour.
- Read a real LDR through the Artix-7 XADC (the Basys 3 brings it out on the JXADC header).
- Prescale the PWM to 1 to 20 kHz for a real lamp driver.
- Share one slow tick between the hold counters to cut flip-flops.
- A time-of-day dimming profile (for example 100% until midnight, 50% after).
