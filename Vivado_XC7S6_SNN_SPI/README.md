# XC7S6 board: SNN with SPI IMU (team design)

This is the team's design for the XC7S6 boards made in the course: Spartan-7 xc7s6ftgb196-2 with a 12 MHz clock. There is no processor. The SNN is started by the window logic, and the class is sent by a UART transmitter written in VHDL.

```
IMU (SPI) → imu_iir_lite (IIR, 2 biquads) → windower → BRAM → snn_mlp (XC7S6 version) → tx_mod (UART)
```

- `sbigd/` holds the Vivado 2026.1 project, sources only (`constr_mads.xdc` = the pins of the team's board).
- The SNN IP is `../../SNN/hls_ip/xc7s6`.
- The project lists two extra outputs, `sout_gpio` and `shift_load_gpio`. They copy the UART and "prediction ready" to pins for a scope.

The live result for this design is 68.0 % (250 gestures; `../Results`).

**Build.** Use `../Tools/Vivado_2026_upgrade` → `build_xc7s6_spi 1`.

My own board uses the same design with an I2C IMU: `../HomeMade_XC7S6_SNN_I2C`.
