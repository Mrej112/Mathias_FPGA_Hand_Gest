## =====================================================================
##  rw_snn.xdc - pins for the SNN design (Mads' sbigd block design) on
##  Mathias' home-made XC7S6 board (xc7s6ftgb196-2), IMU on I2C.
##  Pin numbers are the same as in RW_IMU_Lite\constraints\rw_imu.xdc,
##  which is verified on this board.
## =====================================================================

## Configuration (same as RW_IMU_Lite)
set_property CFGBVS VCCO        [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33  [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

## 12 MHz clock
set_property -dict {PACKAGE_PIN H4 IOSTANDARD LVCMOS33} [get_ports sysclk]
create_clock -name sys_clk -period 83.333 [get_ports sysclk]

## Buttons - active-low with pull-ups, as the design expects
##   btn_en = BUTTON_1 (start a 3 s window), rst = BUTTON_3 (reset)
set_property -dict {PACKAGE_PIN D2 IOSTANDARD LVCMOS33 PULLUP true} [get_ports btn_en]
set_property -dict {PACKAGE_PIN B1 IOSTANDARD LVCMOS33 PULLUP true} [get_ports rst]
set_false_path -from [get_ports {btn_en rst}]

## UART TX (prediction out)
set_property -dict {PACKAGE_PIN F1 IOSTANDARD LVCMOS33} [get_ports sout]

## IMU on I2C (10 k pull-ups on the board, internal pull-ups as backup)
set_property -dict {PACKAGE_PIN P10 IOSTANDARD LVCMOS33 PULLUP true} [get_ports imu_sda]
set_property -dict {PACKAGE_PIN P11 IOSTANDARD LVCMOS33 PULLUP true} [get_ports imu_scl]

## LEDs (active-high on this board)
##   leds[0] window done, leds[1] prediction ready, leds[2] SNN idle, leds[3] SNN done
set_property -dict {PACKAGE_PIN N14 IOSTANDARD LVCMOS33} [get_ports {leds[0]}]
set_property -dict {PACKAGE_PIN M14 IOSTANDARD LVCMOS33} [get_ports {leds[1]}]
set_property -dict {PACKAGE_PIN L14 IOSTANDARD LVCMOS33} [get_ports {leds[2]}]
set_property -dict {PACKAGE_PIN J14 IOSTANDARD LVCMOS33} [get_ports {leds[3]}]
