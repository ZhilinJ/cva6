# AC701 UG952 and Vivado Board Store AC701 v1.4
set_property -dict {PACKAGE_PIN R3 IOSTANDARD LVDS_25} [get_ports sys_clk_p]
set_property -dict {PACKAGE_PIN P3 IOSTANDARD LVDS_25} [get_ports sys_clk_n]
# Board oscillator: 200 MHz. Vivado derives the 40 MHz CPU clock from the MMCM.
create_clock -period 5.000 -name sys_clk [get_ports sys_clk_p]
set_property -dict {PACKAGE_PIN U4 IOSTANDARD LVCMOS15} [get_ports cpu_reset]
set_property -dict {PACKAGE_PIN M26 IOSTANDARD LVCMOS33} [get_ports pass_led]
set_property -dict {PACKAGE_PIN U19 IOSTANDARD LVCMOS18} [get_ports uart_tx]
set_property -dict {PACKAGE_PIN T19 IOSTANDARD LVCMOS18} [get_ports uart_rx]
set_false_path -from [get_ports uart_rx] -to [get_pins {soc/uart/rx_sync_reg[0]/D}]
# SW8 feeds the asynchronous reset synchronizer. The LED is a visual output.
set_false_path -from [get_ports cpu_reset]
set_false_path -to [get_ports pass_led]
# The USB-UART bridge receives TX asynchronously.
set_false_path -to [get_ports uart_tx]

set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
