# PYNQ-Z2: CNN and SNN (Vivado project)

`final_proj_emb_imu_intf/` holds the team's project (Vivado 2025.1), with only the sources kept: `.xpr`, block designs, IP settings, VHDL and constraints. It has three block designs:

| Design | Network | Use |
|---|---|---|
| `design_1` | CNN (`gesture_detect`) | CNN tests |
| `design_2` | none | IMU, filter and window only (no network) |
| `design_3` | SNN (`snn_mlp`) | SNN tests (top design in the `.xpr`) |

All three have the same chain. Each block, then its source file:

| Block | Source |
|---|---|
| IMU over SPI on Pmod JB (`spi_ctrl`, `Addr_Counter`, `Addr_ctrl`, `concat_nibbles`) | `imports/` |
| Filter selected with SW1–SW0: 00/11 IIR, 01 raw, 10 FIR | `imu_filter.vhd` |
| 3 s window into BRAM, started with BTN0 | `windower.vhd`, `bram_fpga_driver.vhd` |
| `window_done` to the PS through AXI GPIO; LED0 shows it | |

The PS starts the network over AXI-Lite. The network reads the BRAM through m_axi. The PS prints the class 0–4 over UART.

**Build (Vivado 2026.1).** Use `../Tools/Vivado_2026_upgrade` (`build_pynq_cnn 1` / `build_pynq_snn 1`). Or open the `.xpr` in Vivado 2025.1. The IP repositories point to `../../CNN/hls_ip` and `../../SNN/hls_ip/pynq`.

**`exports/`.** The hardware exports (bitstream included) from the builds that were tested: `PYNQ_CNN_cnn_gesture_det_1_1.xsa` and `PYNQ_SNN_snn_gest_3_2.xsa`. Make a Vitis platform from one of them.

**PS program.** `../Vivado_PYNQ_DFX/sw/helloworld.c`. For a CNN-only or SNN-only build, use its main loop without the reconfiguration part:
1. Wait for a rising edge on GPIO bit 0.
2. `Start`.
3. Wait for `IsDone`.
4. `Get_prediction`.
5. Print the result.
