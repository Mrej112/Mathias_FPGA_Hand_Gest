# FIR vs IIR on the XC7S6 – same build, comparable cost

`imu_iir_lite.vhd` is the IIR filter used on the XC7S6 boards. `imu_fir_lite.vhd` is its
FIR twin: same ports, same input/output handling, one shared multiplier for all six axes.
Only the filter engine differs. Both use the deployed fixed-point coefficients in `model/`:
- FIR: 32 taps, s16.17;
- IIR: 2 biquads, Direct Form I, b in s16.15, a in s16.14.

`make_filter_cost.tcl` does the following for each filter, in its own Vivado project:
1. simulates it against the bit-exact Python model (`model/filter_model.py` →
   `model/tv_*.mem`: 300 samples × 6 axes) and stops if it doesn't print PASS;
2. synthesises and implements the filter alone (out-of-context) for xc7s6ftgb196-2 at 12 MHz;
3. writes utilization, timing and power reports and a summary.

Run: Vivado Tcl Console → `source {<this folder>/make_filter_cost.tcl}` (about 5 min,
output in `build/`). Our results are in `reports/`:

| Filter only, post-route | FIR | IIR |
|---|---|---|
| LUT (of which LUT memory) | 280 (127) | 468 (162) |
| FF | 139 | 308 |
| DSP / BRAM | 1 / 0 | 2 / 0 |
| WNS @ 12 MHz | 73.6 ns | 71.2 ns |
| Power, total / dynamic | 17 / 1 mW | 18 / 2 mW |
| Clocks per value | 35 | 15 |
| Multiplications per value | 32 | 10 |
| Stored per axis | 32 × 16 bit | 8 × 32 bit |

The FIR has more multiplications but is smaller here: both filters reuse one multiplier,
and the IIR's feedback needs 32-bit state, a 16 × 32-bit product (2 DSPs) and saturation.
