# Filter cost builds (out-of-context): only the 12 MHz clock of the home-made XC7S6 board.
create_clock -period 83.333 -name sysclk [get_ports clk]
