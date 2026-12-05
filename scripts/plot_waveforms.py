#!/usr/bin/env python3
"""
plot_waveforms.py

Draws the README figures from real simulation dumps, so the pictures always
match the RTL.

    make wave

or by hand, after running tb_top and tb_dusk_compare with +vcd:

    python3 scripts/plot_waveforms.py sim/build docs/images

Needs only matplotlib.
"""

import os
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CLK_NS = 10


# ----------------------------------------------------------------------------
# minimal VCD reader: {signal_path: [(time_ns, value_str), ...]}
# ----------------------------------------------------------------------------
def read_vcd(path, wanted):
    ids, scope, data = {}, [], {w: [] for w in wanted}
    timescale_ps, t, in_header = 1, 0.0, True
    with open(path) as f:
        for line in f:
            tok = line.split()
            if not tok:
                continue
            if in_header:
                if tok[0] == "$timescale":
                    ts = " ".join(tok[1:]).replace("$end", "").strip() or next(f).strip()
                    num = int("".join(c for c in ts if c.isdigit()))
                    unit = ts.lstrip("0123456789").strip()
                    timescale_ps = num * {"s": 10**12, "ms": 10**9, "us": 10**6,
                                          "ns": 10**3, "ps": 1}[unit]
                elif tok[0] == "$scope":
                    scope.append(tok[2])
                elif tok[0] == "$upscope":
                    scope.pop()
                elif tok[0] == "$var":
                    full = ".".join(scope + [tok[4]])
                    if full in data:
                        ids.setdefault(tok[3], []).append(full)
                elif tok[0] == "$enddefinitions":
                    in_header = False
                continue
            c = tok[0][0]
            if c == "#":
                t = int(tok[0][1:]) * timescale_ps / 1000.0
            elif c in "01xXzZ" and len(tok) == 1:
                for full in ids.get(tok[0][1:], []):
                    data[full].append((t, tok[0][0]))
            elif c in "bB":
                for full in ids.get(tok[1], []):
                    data[full].append((t, tok[0][1:]))
    for w in wanted:
        if not data[w]:
            sys.exit(f"signal not found in {path}: {w}")
    return data


def to_int(v):
    try:
        return int(v, 2)
    except ValueError:
        return None


def sampled(series, t_end, step=CLK_NS):
    """value of the signal at every clock, as a list of ints (x -> 0)"""
    out, i, cur = [], 0, 0
    n = int(t_end // step)
    for k in range(n):
        t = k * step + step / 2
        while i < len(series) and series[i][0] <= t:
            v = to_int(series[i][1])
            cur = v if v is not None else 0
            i += 1
        out.append(cur)
    return out


def tidy(ax):
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)


STATE_NAMES = {0: "DAY", 1: "NIGHT", 2: "FAULT"}


# ----------------------------------------------------------------------------
def dusk_figure(vcd, out):
    top = "tb_dusk_compare"
    s = read_vcd(vcd, [f"{top}.ldr_raw", f"{top}.state_plain", f"{top}.state_filtered"])
    t_end = max(t for t, _ in s[f"{top}.ldr_raw"]) + 2000
    raw = sampled(s[f"{top}.ldr_raw"], t_end)
    sp = sampled(s[f"{top}.state_plain"], t_end)
    sf = sampled(s[f"{top}.state_filtered"], t_end)
    t_us = [k * CLK_NS / 1000 for k in range(len(raw))]

    def count(x):
        return sum(1 for a, b in zip(x, x[1:]) if a != b)

    fig, axs = plt.subplots(3, 1, figsize=(12, 6), dpi=150, sharex=True,
                            gridspec_kw={"height_ratios": [2.2, 1, 1]})
    ax = axs[0]
    ax.plot(t_us, raw, color="#555555", lw=0.6)
    ax.axhline(80, color="#c62828", lw=1, ls="--")
    ax.axhline(100, color="#1565c0", lw=1, ls="--")
    ax.text(t_us[0], 81, "80: go dark", va="bottom", fontsize=8, color="#c62828")
    ax.text(t_us[0], 101, "100: go bright", va="bottom", fontsize=8, color="#1565c0")
    ax.set_ylabel("ldr_raw", fontsize=9)
    ax.set_title("Same noisy sunset into both configurations", fontsize=10, loc="left")
    tidy(ax)

    for ax, st, name, col in ((axs[1], sp, "no filter (first version)", "#c62828"),
                              (axs[2], sf, "hysteresis + hold time", "#2e7d32")):
        ax.step(t_us, st, where="post", color=col, lw=0.8)
        ax.set_yticks([0, 1])
        ax.set_yticklabels(["DAY", "NIGHT"], fontsize=8)
        ax.set_ylim(-0.3, 1.5)
        ax.text(0.01, 1.32, f"{name}: {count(st)} state changes", transform=ax.get_yaxis_transform(),
                fontsize=9, color=col)
        tidy(ax)
    axs[2].set_xlabel("time (us)   [simulation: HOLD_CYCLES = 64 so it fits on one plot]", fontsize=9)
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)
    return count(sp), count(sf)


def night_figure(vcd, out):
    top = "tb_top"
    names = [f"{top}.ldr_raw", f"{top}.state", f"{top}.pwm_out",
             f"{top}.dut.u_ldr.ldr_dark", f"{top}.dut.u_ldr.sensor_fault"]
    s = read_vcd(vcd, names)
    t_end = max(t for t, _ in s[f"{top}.state"]) + 3000
    raw = sampled(s[names[0]], t_end)
    st = sampled(s[names[1]], t_end)
    pwm = sampled(s[names[2]], t_end)
    dark = sampled(s[names[3]], t_end)
    flt = sampled(s[names[4]], t_end)
    n = len(raw)
    t_us = [k * CLK_NS / 1000 for k in range(n)]

    # lamp brightness = PWM averaged over one 256-clock period
    bright, acc = [], 0
    for k in range(n):
        acc += pwm[k]
        if k >= 256:
            acc -= pwm[k - 256]
        bright.append(acc / 256.0)

    fig, axs = plt.subplots(4, 1, figsize=(12, 6.4), dpi=150, sharex=True,
                            gridspec_kw={"height_ratios": [1.8, 0.9, 1, 1.4]})
    axs[0].plot(t_us, raw, color="#555555", lw=0.6)
    for y, c in ((80, "#c62828"), (100, "#1565c0"), (10, "#888888"), (245, "#888888")):
        axs[0].axhline(y, color=c, lw=0.8, ls="--")
    axs[0].set_ylabel("ldr_raw", fontsize=9)
    axs[0].set_title("tb_top: one simulated night (HOLD_CYCLES = 16, BLINK_HALF = 2048)",
                     fontsize=10, loc="left")

    axs[1].step(t_us, [d * 1.0 for d in dark], where="post", color="#1565c0", lw=1, label="ldr_dark")
    axs[1].step(t_us, [f * 1.0 + 1.3 for f in flt], where="post", color="#ef6c00", lw=1, label="sensor_fault")
    axs[1].set_yticks([0.5, 1.8])
    axs[1].set_yticklabels(["ldr_dark", "sensor_fault"], fontsize=8)
    axs[1].set_ylim(-0.2, 2.5)

    axs[2].step(t_us, st, where="post", color="#4a148c", lw=1.2)
    axs[2].set_yticks([0, 1, 2])
    axs[2].set_yticklabels(["DAY", "NIGHT", "FAULT"], fontsize=8)
    axs[2].set_ylim(-0.4, 2.4)

    axs[3].fill_between(t_us, bright, step="post", color="#f9a825", alpha=0.8, lw=0)
    axs[3].set_ylim(0, 1.05)
    axs[3].set_ylabel("lamp\nbrightness", fontsize=9)
    axs[3].set_xlabel("time (us)", fontsize=9)

    # label the phases above the state plot
    changes = [0] + [k for k in range(1, n) if st[k] != st[k - 1]] + [n - 1]
    for a, b in zip(changes, changes[1:]):
        if b - a > 600:
            axs[2].text((t_us[a] + t_us[b]) / 2, 2.15, STATE_NAMES.get(st[a + 1], "?"),
                        ha="center", fontsize=8, color="#4a148c")
    for ax in axs:
        tidy(ax)
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)


def main(build, outdir):
    os.makedirs(outdir, exist_ok=True)
    a, b = dusk_figure(os.path.join(build, "tb_dusk_compare.vcd"),
                       os.path.join(outdir, "dusk_comparison.png"))
    print(f"dusk: {a} changes without filter, {b} with")
    night_figure(os.path.join(build, "tb_top.vcd"), os.path.join(outdir, "night_cycle.png"))
    print(f"wrote {outdir}/dusk_comparison.png and {outdir}/night_cycle.png")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
