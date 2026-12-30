# IMU Gesture Recognition on FPGA – CNN vs SNN

Mathias Rønne Reeder · Embedded Systems MiniProject, SDU · December 2026

<p align="center">
  <img src="Pictures/01_Boards/Boards_HomeMade_and_PYNQ_1.jpg" width="48%" alt="PYNQ-Z2 and the home-made XC7S6 board">
  <img src="Pictures/10_Live_Tests/HomeMade_Board_I2C_live_test_terminal.jpg" width="48%" alt="Live test on my own board">
</p>
<p align="center"><i>Left: the PYNQ-Z2 and my home-made XC7S6 board. Right: live test on my board, with the answers counted on the PC.</i></p>

Five hand gestures (circle, square, triangle, line, idle) are recognised from a 6-axis IMU:

```
IMU (104 Hz) → SPI/I2C reader → low-pass filter (FIR or IIR) → 3 s window (310 × 6) → BRAM
            → CNN or SNN accelerator (HLS) → class 0–4 over UART
```

<p align="center"><img src="Pictures/07_Block_Designs/Vivado_BlockDesign_CNN_PYNQ_annotated.png" width="90%" alt="Annotated Vivado block design, CNN on the PYNQ-Z2"></p>
<p align="center"><i>CNN design on the PYNQ-Z2: 1 SPI controller · 2 filter · 3 window control · 4 BRAM driver · 5 BRAM · 6 GPIO · 7 ARM · 8 CNN IP.</i></p>

It runs on three hardware setups:
- **PYNQ-Z2:** CNN, SNN, and runtime CNN ↔ SNN swapping with Dynamic Function eXchange (DFX).
- **XC7S6 boards made in the course:** SNN only.
  - The team's board reads its IMU over SPI.
  - My home-made board reads its IMU over I2C.

**This repository contains everything used for my report and my board.** Nothing needs to be downloaded from elsewhere. It was put together from the team repository (https://github.com/Fred0809/FPGA_Hand_Gest), with only the source files kept (no generated Vivado output), plus my own work:
- the I2C port of the SNN design to my board;
- the FIR vs IIR cost comparison on the XC7S6;
- the CNN C-simulation on the full test split;
- the filter analysis and result figures.

Video: https://youtu.be/1MVYDUC4kJ8 · Report: handed in separately (PDF)

## Contents (in the order of the data flow)

| Folder | What it holds | Assignment point |
|---|---|---|
| [`Dataset/`](Dataset/) | Recordings, augmented training set, logger scripts, live-test logs | Data collection |
| [`Filter_Design/`](Filter_Design/) | Spectrum analysis and FIR/IIR design in MATLAB (6 Hz pass, 12 Hz stop), IMU settings | Filter design, sampling rate |
| [`Filter_Analysis/`](Filter_Analysis/) | Group delay, IIR stability (poles/zeros), 2 Hz → 6 Hz test | Delay and stability |
| [`Filter_Cost_XC7S6/`](Filter_Cost_XC7S6/) | FIR and IIR built the same way for the XC7S6, checked against a bit-exact model; LUT/FF/DSP, timing, power | Filter cost on the PCB FPGA |
| [`CNN/`](CNN/) | Training notebook, HLS C++ source and weights, exported HLS IP | CNN model and accelerator |
| [`CNN_CSim_TestSplit/`](CNN_CSim_TestSplit/) | HLS C-sim of the CNN IP on all 1,833 test windows + float/fixed-point reference | Software ↔ hardware agreement |
| [`SNN/`](SNN/) | Training script (snnTorch), HLS C++ for PYNQ and XC7S6, exported HLS IPs | SNN model and accelerator |
| [`Vivado_PYNQ_CNN_SNN/`](Vivado_PYNQ_CNN_SNN/) | PYNQ-Z2 Vivado project: CNN design and SNN design; hardware exports (.xsa) | PS/PL system on the PYNQ |
| [`Vivado_PYNQ_DFX/`](Vivado_PYNQ_DFX/) | PYNQ-Z2 DFX project (CNN ↔ SNN at runtime), PS program, partial bitstreams | Partial reconfiguration |
| [`Vivado_XC7S6_SNN_SPI/`](Vivado_XC7S6_SNN_SPI/) | Team's XC7S6 project: SNN with SPI IMU and UART | SNN on the PCB FPGA |
| [`HomeMade_XC7S6_SNN_I2C/`](HomeMade_XC7S6_SNN_I2C/) | My board: I2C IMU controller, pins, build script, reports | SNN on my PCB |
| [`Results/`](Results/) | Live confusion matrices (recall, precision), made from the logs | Accuracy, precision/recall |
| [`Report_Figures/`](Report_Figures/) | Block designs, oscilloscope check of the 104 Hz sampling, photos | Documentation |
| [`Pictures/`](Pictures/) | All photos and screenshots: boards, filter design, scope, Vivado/HLS reports, live tests | Documentation |
| [`Tools/`](Tools/) | Script that rebuilds every Vivado project in Vivado 2026.1 | Reproducibility |

## Main results

| | CNN, PYNQ-Z2 | SNN, PYNQ-Z2 | SNN, XC7S6 (SPI) | SNN, home-made XC7S6 (I2C) |
|---|---|---|---|---|
| Parameters | 11,355 | 2,693 | 2,693 | 2,693 |
| Live accuracy (new gestures) | 70.0 % (750) | 69.2 % (250) | 68.0 % (250) | 71.2 % (250) |
| Test split, software / HLS C-sim | 72.4 % / 72.4 % | 76.9 % / 76.6 % | – | – |
| Inference time | 1.76 ms (125 MHz) | 16.6 ms (125 MHz) | 131 ms (12 MHz) | 131 ms (12 MHz, same IP) |

<p align="center"><img src="Results/confmat_live_4.png" width="100%" alt="Live confusion matrices"></p>
<p align="center"><i>Live confusion matrices (rows: drawn gesture, columns: predicted). Square and triangle are mixed up most.</i></p>

| Filter (104 Hz; pass 6 Hz, stop 12 Hz) | FIR, 32 taps | IIR, 4th-order elliptic |
|---|---|---|
| Delay, design / measured | 149 ms / 146–157 ms | 61–110 ms / 70–83 ms |
| XC7S6 cost (LUT / FF / DSP), filter only | 280 / 139 / 1 | 468 / 308 / 2 |

The IIR is used because it has half the delay and a much sharper cutoff, not because it is cheaper.

<p align="center"><img src="Pictures/05_Filter_Design/square_01_20261216_121123_compare_acc_x_with_delay_markers.png" width="70%" alt="Raw vs FIR vs IIR on a square gesture"></p>
<p align="center"><i>Raw vs FIR vs IIR on a recorded square (accelerometer x), with the delay of each filter marked.</i></p>

## How to reproduce

**Python only, no FPGA tools.** Install `numpy scipy matplotlib scikit-learn`, plus `torch snntorch` for training.

| Step | How |
|---|---|
| Train the CNN | `CNN/training/cnn_training.ipynb` |
| Train the SNN | `python SNN/training/snn_gestures_train_csv_direct.py` |
| CNN check, float vs fixed point | `python CNN_CSim_TestSplit/reference/cnn_reference.py` |
| Filter figures | `python Filter_Analysis/make_filter_figures.py` |
| Bit-exact filter model | `python Filter_Cost_XC7S6/model/filter_model.py ...` |
| Confusion matrices | `python Results/make_confmat_figure.py` |

**Vitis HLS 2026.1.** Run `CNN_CSim_TestSplit/run_csim.bat`.

**Vivado 2026.1.** In the Tcl Console:

```tcl
source {<repo>/Tools/Vivado_2026_upgrade/upgrade_vivado_project.tcl}
build_pynq_cnn 1      ;# or build_pynq_snn 1, build_dfx 1, build_xc7s6_spi 1
source {<repo>/HomeMade_XC7S6_SNN_I2C/make_rw_snn.tcl}
make_rw_snn           ;# my board
```

Write the full path to the repository with forward slashes `/`, inside `{ }`. In Tcl a `\` is an escape character, so a Windows path with `\` does not work.

Builds go to `<repo>/build/`, which git ignores. The projects in the repository are not changed. Each `.xpr` already points to the HLS IPs in `CNN/hls_ip` and `SNN/hls_ip`.

**Without building.** The tested hardware exports (bitstream included) are in `Vivado_PYNQ_CNN_SNN/exports` and `Vivado_PYNQ_DFX/exports`.

## Changes to the team files

Only what was needed to make them work from this repository:
- relative paths in place of personal ones (IP repositories, dataset);
- one SNN header renamed to the name the code includes (`SNN/hls/norm_fixed.h`);
- one comment line in the XC7S6 `imu_iir_lite.vhd`;
- a ±4 g note in `Filter_Design/README.md`.
