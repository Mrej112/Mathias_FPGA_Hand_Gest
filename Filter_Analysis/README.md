# Filter analysis

`make_filter_figures.py` reads the deployed coefficients (`../Filter_Cost_XC7S6/model`)
and makes the figures below.

* `filter_delay_polezero` – (a) group delay. The FIR is constant at 149 ms; the IIR goes
  from 61 to 110 ms in the 0.5–5 Hz gesture band and peaks at 220 ms near 6.2 Hz. The
  measured delays are marked. (b) IIR poles and zeros after quantisation: poles at
  |p| = 0.95 (6.2 Hz) and 0.84 (3.0 Hz), all inside the unit circle, so the filter is
  stable. The FIR has all 31 poles at z = 0, so it is always stable.
* `iir_2hz_6hz_demo` – 2 Hz then 6 Hz through the IIR: the 6 Hz part comes out later and
  keeps ringing (phase distortion). The FIR shifts everything by exactly 149 ms.
