# Pictures

Photos and screenshots from the whole project, sorted by topic. Large photos are scaled down to 1800 px.

| Folder | What it shows |
|---|---|
| [`01_Boards/`](01_Boards/) | The PYNQ-Z2 with its LSM6DSO32 IMU breakout and buttons, and the home-made XC7S6 board in its case (IMU axes drawn on the lid) |
| [`02_PYNQ_Filter_Switches/`](02_PYNQ_Filter_Switches/) | Switch settings on the PYNQ-Z2 that select raw, FIR or IIR output |
| [`03_Dataset/`](03_Dataset/) | The recorded dataset file |
| [`04_IMU_Settings/`](04_IMU_Settings/) | Datasheet tables used for the IMU settings (output data rate, full scale, bandwidth) on both IMUs |
| [`05_Filter_Design/`](05_Filter_Design/) | MATLAB spectra of the gestures, the FIR and IIR designs, their magnitude responses, and raw vs FIR vs IIR on a recorded square |
| [`06_Oscilloscope/`](06_Oscilloscope/) | SPI bus measurement: one IMU read every 9.6 ms (104 Hz) and the decoded register reads |
| [`07_Block_Designs/`](07_Block_Designs/) | System block diagram and the Vivado block designs (CNN, SNN, DFX on the PYNQ-Z2; SNN on the XC7S6) |
| [`08_Vivado_Reports/`](08_Vivado_Reports/) | Utilization, timing and power reports for every design |
| [`09_HLS_Estimates/`](09_HLS_Estimates/) | Vitis HLS latency and resource estimates for the SNN |
| [`10_Live_Tests/`](10_Live_Tests/) | Live tests: confusion matrices from the boards, terminal output, and my board recognising gestures live over I2C |
