# SNN on my home-made XC7S6 board (IMU on I2C)

The team's XC7S6 design (`../Vivado_XC7S6_SNN_SPI`) reads its IMU over SPI. On my board the on-board IMU is wired for I2C (address 0x6B), and the pins are different. `make_rw_snn.tcl` copies the team project into `../build/rw_snn` and changes only what has to change. Window, IIR filter, BRAM, SNN IP and UART stay the same.

| Change | Why |
|---|---|
| `spi_ctrl` → `i2c_ctrl` (this folder) | IMU on I2C. Same ports and the same byte-by-byte handshake, so `Addr_Counter`, `Addr_ctrl` and `concat_nibbles` are unchanged. Samples start on an exact 104 Hz tick |
| Accelerometer range from `WHO_AM_I` | ±4 g as in the training data, whichever chip is fitted: 0x40 on an LSM6DSO32, 0x48 on an LSM6DS3/-TR-C (where 0x40 would only give ±2 g, the power-up default). Gyro: 104 Hz, ±250 dps |
| `rw_snn.xdc` instead of `constr_mads.xdc` | This board's pins (below) |
| Debug outputs `sout_gpio`, `shift_load_gpio` removed | This board has no pins for them. Only the ports are removed; the UART itself is unchanged |
| LED inverter removed | LEDs on this board are active-high |
| Global synthesis for the block design | Out-of-context synthesis turns the I2C tristate pins into plain logic |

## Pins (`rw_snn.xdc`, checked against the board's pin list)

| Signal | Pin | Board part |
|---|---|---|
| `sysclk` | H4 | 12 MHz oscillator |
| `btn_en` | D2 | BUTTON_1: start a 3 s window (active-low with pull-up; the design inverts it) |
| `rst` | B1 | BUTTON_3: reset (active-low with pull-up; the design's reset is active-low) |
| `sout` | F1 | UART TX to the FTDI chip: the class as one byte |
| `imu_sda`, `imu_scl` | P10, P11 | On-board IMU, I2C (pull-ups) |
| `leds[0..3]` | N14, M14, L14, J14 | LED_1 window done (off while recording the 3 s), LED_2 prediction ready, LED_3 SNN idle (off while the SNN runs), LED_4 SNN done. LED_2 and LED_4 are one-clock pulses (83 ns) and cannot be seen |

## Build (Vivado 2026.1)

```tcl
source {<repo>/HomeMade_XC7S6_SNN_I2C/make_rw_snn.tcl}
make_rw_snn          ;# project + bitstream + reports in <repo>/build/rw_snn
```

Write the full path to the repository with forward slashes `/`, inside `{ }`. In Tcl a `\` is an escape character, so a Windows path with `\` does not work.

Everything comes from this repository: the team project, the SNN IP (`../SNN/hls_ip/xc7s6`) and the files in this folder. Program the board with `build/rw_snn/sbigd.runs/impl_1/design_1_wrapper.bit`.

## Live test

The board sends the class as one raw byte (0 circle, 1 square, 2 triangle, 3 line, 4 idle) at 9600 baud, 8N1, on the board's USB-serial port.

```
python live_test.py COM5                  # print each prediction
python live_test.py COM5 --label circle   # also save it, with the drawn gesture
```

Press BUTTON_1 and draw the gesture within 3 s. LED_1 is off while the window records and comes back on when it is full. Then LED_3 blinks off for about 0.13 s while the SNN runs, and the class is printed.

**Timing on a scope.** Probe LED_1 (pin N14) and LED_3 (pin L14) on the FPGA side of the LED resistors. LED_1 low = window time. LED_3 low = SNN inference time. The UART byte can be measured on F1.

## Results (`results/`, final build with the `WHO_AM_I` range selection)

| LUT | FF | BRAM | DSP | IO | WNS @ 12 MHz | Power (Vivado) |
|---|---|---|---|---|---|---|
| 3,259 (86.9 %) | 1,755 | 4.5 (90 %) | 5 | 10 | 63.9 ns | 27 mW (7 mW dynamic) |

All constraints are met and no port is left unconstrained. The three screenshots in `results/` are from the first I2C build (3,248 LUT, WNS 67.3 ns).

**Live test:** **71.2 %**, 250 gestures, 50 of each. Recall: circle 70 %, square 28 %, triangle 72 %, line 88 %, idle 98 %. Most squares (33 of 50) were read as triangle. Log: `live_test_xc7s6_i2c.npz` (copied to `../Dataset/live_tests/SNN_XC7S6_I2C`). Matrix: `../Results/confmat_live_4`.

![Live test on my board](results/HomeMade_Board_I2C_live_test_terminal.jpg)

*`live_test.py` running while I draw circles with my board (photo in `results/`).*
