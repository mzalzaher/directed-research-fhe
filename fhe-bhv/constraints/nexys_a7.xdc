## Nexys A7-100T pins used by rtl/board/nexys_a7_top.sv
## (taken from Digilent's Nexys-A7-100T-Master.xdc; only the pins in use)
##
## The design is built for synthesis and place and route only. The two
## outputs only need real pins so the tools keep the logic; Pmod JA 1 and 2
## are used.

## 100 MHz clock
set_property -dict { PACKAGE_PIN E3  IOSTANDARD LVCMOS33 } [get_ports CLK100MHZ]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports CLK100MHZ]

## Reset (red CPU RESET button, active low)
set_property -dict { PACKAGE_PIN C12 IOSTANDARD LVCMOS33 } [get_ports CPU_RESETN]

## Outputs: Pmod JA pins 1 and 2
set_property -dict { PACKAGE_PIN C17 IOSTANDARD LVCMOS33 } [get_ports done]
set_property -dict { PACKAGE_PIN D18 IOSTANDARD LVCMOS33 } [get_ports result]

## The reset goes through a synchronizer, and the outputs leave the chip:
## no timing on them, so the timing report is about the bootstrap itself
set_false_path -from [get_ports CPU_RESETN]
set_false_path -to   [get_ports {done result}]

## Configuration bank voltage (as in the master file)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
