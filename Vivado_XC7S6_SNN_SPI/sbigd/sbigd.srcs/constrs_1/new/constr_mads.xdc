## Constraints for SUPER AWESOME BOARD

# CLOCK
set_property -dict { PACKAGE_PIN G11    IOSTANDARD LVCMOS33 } [get_ports { sysclk }];
create_clock -name sys_clk -period 83.333 [get_ports { sysclk }];

# Flash bitstream properties
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property CONFIG_MODE SPIx4 [current_design]

# BUTTONS
set_property -dict { PACKAGE_PIN A2    IOSTANDARD LVCMOS33 } [get_ports { btn_en }];
#set_property -dict { PACKAGE_PIN A3    IOSTANDARD LVCMOS33 } [get_ports { pin_But1 }];
#set_property -dict { PACKAGE_PIN A4    IOSTANDARD LVCMOS33 } [get_ports { pin_But2 }];
set_property -dict { PACKAGE_PIN A5    IOSTANDARD LVCMOS33 } [get_ports { rst }];

# LEDS
set_property -dict { PACKAGE_PIN B14    IOSTANDARD LVCMOS33 } [get_ports { leds[0] }];
set_property -dict { PACKAGE_PIN C14    IOSTANDARD LVCMOS33 } [get_ports { leds[1] }];
set_property -dict { PACKAGE_PIN D13    IOSTANDARD LVCMOS33 } [get_ports { leds[3] }];
set_property -dict { PACKAGE_PIN D14    IOSTANDARD LVCMOS33 } [get_ports { leds[2] }];

# GPIO
set_property -dict { PACKAGE_PIN F1    IOSTANDARD LVCMOS33 } [get_ports { sout_gpio }];
set_property -dict { PACKAGE_PIN G1    IOSTANDARD LVCMOS33 } [get_ports { shift_load_gpio }];
#set_property -dict { PACKAGE_PIN H1    IOSTANDARD LVCMOS33 } [get_ports { pin_misc2 }];
#set_property -dict { PACKAGE_PIN P3    IOSTANDARD LVCMOS33 } [get_ports { pin_misc3 }];
#set_property -dict { PACKAGE_PIN P10    IOSTANDARD LVCMOS33 } [get_ports { pin_misc4 }];
#set_property -dict { PACKAGE_PIN N10    IOSTANDARD LVCMOS33 } [get_ports { pin_misc5 }];

# PMOD
#set_property -dict { PACKAGE_PIN B2    IOSTANDARD LVCMOS33 } [get_ports { MISO }];
#set_property -dict { PACKAGE_PIN B3    IOSTANDARD LVCMOS33 } [get_ports { MOSI }];
#set_property -dict { PACKAGE_PIN B5    IOSTANDARD LVCMOS33 } [get_ports { SPICLK }];
#set_property -dict { PACKAGE_PIN B6    IOSTANDARD LVCMOS33 } [get_ports { pin_PMODNbus4 }];
#set_property -dict { PACKAGE_PIN F12    IOSTANDARD LVCMOS33 } [get_ports { pin_PMODNbus5 }];
#set_property -dict { PACKAGE_PIN F13    IOSTANDARD LVCMOS33 } [get_ports { pin_PMODNbus6 }];
#set_property -dict { PACKAGE_PIN F11    IOSTANDARD LVCMOS33 } [get_ports { pin_PMODNbus7 }];

# IMU
set_property -dict { PACKAGE_PIN N14    IOSTANDARD LVCMOS33 } [get_ports { MISO }]; #MISO
set_property -dict { PACKAGE_PIN M14    IOSTANDARD LVCMOS33 } [get_ports { MOSI }]; #MOSI
set_property -dict { PACKAGE_PIN L14    IOSTANDARD LVCMOS33 } [get_ports { SPICLK }]; #CLK
set_property -dict { PACKAGE_PIN J14    IOSTANDARD LVCMOS33 } [get_ports { CS }]; #CS
#set_property -dict { PACKAGE_PIN H14    IOSTANDARD LVCMOS33 } [get_ports { pin_IMUBUS4 }]; #INT1
#set_property -dict { PACKAGE_PIN G14    IOSTANDARD LVCMOS33 } [get_ports { pin_IMUBUS5 }]; #INT2

# UART
set_property -dict { PACKAGE_PIN L2    IOSTANDARD LVCMOS33 } [get_ports { sout }];
#set_property -dict { PACKAGE_PIN L3    IOSTANDARD LVCMOS33 } [get_ports { pin_UART_TXD }];

# FLASH
#set_property -dict { PACKAGE_PIN A8    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_SCK }];
#set_property -dict { PACKAGE_PIN B11    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_SI }];
#set_property -dict { PACKAGE_PIN B12    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_SO }];
#set_property -dict { PACKAGE_PIN C10    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_HOLD }];
#set_property -dict { PACKAGE_PIN C11    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_CS }];
#set_property -dict { PACKAGE_PIN D10    IOSTANDARD LVCMOS33 } [get_ports { pin_Flash_WP }];