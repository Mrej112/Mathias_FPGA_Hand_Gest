# Tools

`Vivado_2026_upgrade/upgrade_vivado_project.tcl` rebuilds the Vivado projects of this repository in Vivado 2026.1:

| Command | Design | Output |
|---|---|---|
| `build_pynq_cnn 1` | PYNQ-Z2, CNN | `build/pynq_cnn` |
| `build_pynq_snn 1` | PYNQ-Z2, SNN | `build/pynq_snn` |
| `build_dfx 1` | PYNQ-Z2, DFX | `build/dfx` |
| `build_xc7s6_spi 1` | XC7S6, SPI IMU | `build/xc7s6_spi` |

Each command does the following:
1. Copies the project to `build/`.
2. Sets the IP repositories to `CNN/hls_ip` and `SNN/hls_ip`.
3. Upgrades the IP.
4. Fixes the one HLS-generated VHDL line that Vivado 2026.1 rejects.
5. Builds the bitstream and writes the reports and a `.xsa`.

All paths are relative to the repository. DFX needs a licence with Dynamic Function eXchange.
