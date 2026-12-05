# Automatic Street Light Controller in Verilog

[![simulate](https://github.com/Sashinth16/Automatic-Street-Light-Controller/actions/workflows/simulate.yml/badge.svg)](https://github.com/Sashinth16/Automatic-Street-Light-Controller/actions/workflows/simulate.yml)

A street light controller written in Verilog for a 100 MHz FPGA clock. It reads an 8-bit light level from an LDR sensor, turns the lamp on at dusk and off at sunrise, dims it with PWM, and blinks it if the sensor reading goes out of range. Developed in Xilinx Vivado, checked by self-checking testbenches that also run in Icarus Verilog on every push.

The core is a 3-state Moore FSM (DAY, NIGHT, FAULT). Most of the engineering is in front of it: hysteresis and a hold-time filter so the lamp doesn't flicker when the light level is noisy at sunset.

![Block diagram](docs/images/block_diagram.svg)

## At a glance

| | |
|---|---|
| Input | 8-bit light reading, 0 = dark, 255 = bright sun |
| Turns on | reading below 80, held for 1 s |
| Turns off | reading at or above 100, held for 1 s (80 to 100 is the hysteresis band) |
| Sensor fault | reading below 10 (open/dead) or above 245 (shorted), held for 1 s |
| Lamp at night | PWM, 230/256 = 89.8% duty, 390.6 kHz |
| Lamp in fault | blinks at 1 Hz (0.5 s on at 50% PWM, 0.5 s off) |
| FSM | Moore, 3 states, fault has priority, synchronous active-low reset |
| Size | ~31 LUTs, 108 flip-flops on 7-series (Yosys estimate) |
| Verification | 5 self-checking testbenches, FSM checked against a reference model for 5000+ clocks |

All thresholds and times are parameters on `top`.

## Why the filter matters

Same noisy sunset (light falling from ~120 to ~60 with ±10 of ADC noise) into two configurations of this design. Without hysteresis and a hold time, which is how the first version of this project worked, the controller flips between DAY and NIGHT **675 times**. With them it switches **once**.

![Dusk comparison](docs/images/dusk_comparison.png)

On a real pole that's the difference between a lamp that switches on at sunset and one that flickers for several minutes. The plot uses a 64-clock hold time so it fits on screen; the real default is 1 second.

## One simulated night

`tb_top` takes the controller through a full cycle: daylight, a noisy dusk (ignored), night, a single bad ADC sample (ignored), the sensor dying (FAULT, blinking), the sensor recovering in the dark (back to NIGHT), a reading of 95 inside the hysteresis band (stays NIGHT), sunrise, a shorted sensor, and recovery.

![One simulated night](docs/images/night_cycle.png)

The bottom row is the lamp brightness: PWM averaged over one 256-clock period. In FAULT you can see the on half (50%) and the off half of the blink. Times are scaled down for simulation (`HOLD_CYCLES = 16`, `BLINK_HALF = 2048`).

## Design

### ldr_sensor

Turns the raw reading into two flags, `ldr_dark` and `sensor_fault`.

- **Input register:** the reading passes through two flip-flops first. On a board it comes from switches or an ADC, not from this clock domain.
- **Hysteresis:** the dark threshold depends on the current output. While bright it goes dark below `DARK_ON` (80). While dark it only goes bright again at `DARK_OFF` (100). Noise around a single threshold can't toggle it.
- **Hold time:** a flag only changes after the new condition has been true for `HOLD_CYCLES` clocks in a row (default 100,000,000 = 1 s). Any shorter glitch resets the counter.
- **Fault:** `sensor_fault` uses the same hold time. Readings of 10 and 245 are still valid; 9 and 246 are faults.

With `HOLD_CYCLES = 1` and `DARK_OFF = DARK_ON` the module behaves exactly like the first version. `tb_dusk_compare` uses that configuration as its "no filter" case.

### fsm_controller

```mermaid
stateDiagram-v2
    [*] --> DAY
    DAY --> NIGHT: ldr_dark
    DAY --> FAULT: sensor_fault
    NIGHT --> DAY: not ldr_dark
    NIGHT --> FAULT: sensor_fault
    FAULT --> NIGHT: fault clears, dark
    FAULT --> DAY: fault clears, bright
```

| State | Code | `led_on` | `led_blink` | Lamp |
|---|---|---|---|---|
| DAY | `00` | 0 | 0 | off |
| NIGHT | `01` | 1 | 0 | 89.8% PWM |
| FAULT | `10` | 0 | 1 | 1 Hz blink |

- Moore machine: outputs depend only on the state, so the lamp can't glitch when an input changes mid-cycle.
- Two blocks: a state register and combinational next-state logic.
- `sensor_fault` wins over `ldr_dark` in every state. When the fault clears, the FSM goes straight to whichever of DAY or NIGHT matches the light.
- Vivado recognises it as an FSM and re-encodes it one-hot (see the synthesis log in `docs/vivado/`).

### pwm_gen

- **PWM:** 8-bit free-running counter, 100 MHz / 256 = 390.6 kHz. The lamp is on while the counter is below the duty value.
- **Blink:** a separate counter toggles a gate every `BLINK_HALF` clocks (default 50,000,000 = 0.5 s), giving a 1 Hz blink. The counter is held in reset outside FAULT, so every fault blink starts with an on half.
- **Output:** `pwm_out` is registered, so the pin can't see a combinational glitch.

## Verification

Every testbench checks its own results and ends with `RESULT: PASS` or `RESULT: FAIL`. The CI badge runs all of them on each push.

| Testbench | What it checks | Result |
|---|---|---|
| `tb_ldr_sensor` | both thresholds and their boundaries (79/80, 99/100, 9/10, 245/246), hysteresis, short dips and spikes ignored, noisy dusk | 17 / 17 |
| `tb_fsm_controller` | DUT compared to a reference model every clock: a directed sequence through all 6 transitions, then 5000 random clocks, plus reset; also checks every transition was hit | 5040 clocks, 0 mismatches |
| `tb_pwm_gen` | DAY 0 high clocks, NIGHT exactly 1840 of 2048 (8 × 230), FAULT on/off halves, blink half-period exactly `BLINK_HALF` | 10 / 10 |
| `tb_top` | the full night above: state at each step, lamp duty in each state, noise and a single glitch ignored | 14 / 14 |
| `tb_dusk_compare` | the same noisy sunset into the filtered and unfiltered configurations | 675 vs 1 changes |

Full output is in [`sim/logs/`](sim/logs).

### What the first version got wrong

The first version simulated fine in Vivado (screenshots in [`docs/vivado/`](docs/vivado), files starting with `v1_`), but the testbenches only drove inputs and didn't check anything. Measuring the outputs found three problems:

1. **The fault "blink" was not visible.** The code comment said the blink toggles every 2²³ clocks (about 12 Hz), but `BLINK_DIV = 4` made it toggle every 16 clocks: a 3.1 MHz chop, faster than the PWM itself. On a real LED it would just look dim. The bursts in `v1_pwm_gen_fast_blink.png` are microseconds apart. Now it's a 1 Hz blink.
2. **Flicker at dusk.** With one threshold and no delay, a reading hovering around 80 switched state on almost every clock (675 changes in the test above).
3. **A single bad sample triggered FAULT.** One 10 ns spike in the reading sent the lamp into FAULT for a cycle.

The FSM itself didn't change. More detail, including why, is in [docs/design_notes.md](docs/design_notes.md).

## Repository layout

```
rtl/                       synthesizable design
  ldr_sensor.v             input register, hysteresis, hold-time filter, fault range
  fsm_controller.v         3-state Moore FSM
  pwm_gen.v                PWM and 1 Hz fault blink
  top.v                    connects the three, all parameters pass through
tb/                        self-checking testbenches
  tb_ldr_sensor.v
  tb_fsm_controller.v      checks against a reference model
  tb_pwm_gen.v
  tb_top.v                 one simulated night
  tb_dusk_compare.v        filtered vs unfiltered on the same input
fpga/
  street_light_basys3.v    board demo: switches = light level, LED0 = lamp
  basys3.xdc               pin constraints for the Digilent Basys 3
sim/logs/                  reference output of every testbench
scripts/
  plot_waveforms.py        draws the figures from the simulation VCDs
docs/
  design_notes.md          decisions, trade-offs and the v1 problems
  images/                  block diagram and figures
  vivado/                  Vivado screenshots and reports from the first version
Makefile                   make / make top / make wave
```

## Running it

### Icarus Verilog (any OS, a few seconds)

```bash
sudo apt install iverilog        # or: brew install icarus-verilog
make                             # all testbenches
make top                         # just one: ldr, fsm, pwm, top, dusk
make wave                        # redraw docs/images/*.png (needs matplotlib)
```

### Vivado

1. Create an RTL project (any 7-series part; Basys 3 is `xc7a35tcpg236-1`).
2. Add `rtl/*.v` as design sources and `tb/*.v` as simulation sources.
3. Right-click a testbench, then **Set as Top**, then **Run Behavioral Simulation**.
4. In the Tcl console, enter `run all`. Each testbench stops itself with `$finish` and prints its result.

To get a VCD as well, enter this in the Tcl console before launching:

```tcl
set_property -name {xsim.simulate.xsim.more_options} -value {-testplusarg vcd} -objects [get_filesets sim_1]
```

## On a board

`fpga/street_light_basys3.v` puts the controller on a Basys 3. The 8 slide switches stand in for the light sensor, and LED0 is the lamp. The hold time is shortened to 0.5 s so it reacts quickly.

| Switches `sw[7:0]` | Reading | Result |
|---|---|---|
| `1100_1000` | 200 | DAY, LED0 off |
| `0011_0010` | 50 | NIGHT, LED0 on |
| `0101_1010` | 90 | inside the band, keeps the last state |
| `0000_0101` | 5 | FAULT, LED0 blinks |
| `1111_1010` | 250 | FAULT, LED0 blinks |

LED15 and LED14 show the FSM state (`00` DAY, `01` NIGHT, `10` FAULT), and the centre button resets. This wrapper builds and lints cleanly, but **I haven't run it on hardware yet**.

## Resource use

| Version | LUTs | Flip-flops | Source |
|---|---|---|---|
| First version | 18 | 19 | Vivado synthesis, `docs/vivado/v1_utilization.rpt` |
| Current | ~31 | ~108 | Yosys `synth_xilinx` estimate |

Most of the extra flip-flops are the 1-second hold counters (27 bits each for the dark and fault filters) and the 0.5 s blink counter. It's still a tiny fraction of even the smallest Artix-7.

## Known limitations

- 390.6 kHz PWM suits an FPGA LED, but a real lamp driven through a MOSFET would normally use 1 to 20 kHz to keep switching losses down. That needs a prescaler on the PWM counter.
- The light reading is a parallel 8-bit input. A real build would read the LDR through an ADC, for example the Artix-7's built-in XADC.
- The two hold counters could share one slow tick (for example 1 kHz) to save about 30 flip-flops.
- Only on/off and fault. No time-of-day dimming or motion sensing.

## Author

**Sashinth M K**  
B.Tech, Electrical Engineering, IIT Kharagpur  
[github.com/Sashinth16](https://github.com/Sashinth16)

MIT licence, see [LICENSE](LICENSE).
