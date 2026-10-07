# Package-pin mapping from AMD/Xilinx Kria-PYNQ and kria-vitis-platforms.
# Logical PMOD[0..7] labels here follow their XDC, not connector pin numbers.
# Verify physical connector orientation/revision before connecting adapters.
# https://github.com/Xilinx/Kria-PYNQ/blob/main/kv260/base/vivado/constraints/base.xdc
set_property -dict {PACKAGE_PIN H12 IOSTANDARD LVCMOS33} [get_ports pulp_jtag_tms]
set_property -dict {PACKAGE_PIN E10 IOSTANDARD LVCMOS33} [get_ports pulp_jtag_tdi]
set_property -dict {PACKAGE_PIN D10 IOSTANDARD LVCMOS33} [get_ports pulp_jtag_tdo]
set_property -dict {PACKAGE_PIN C11 IOSTANDARD LVCMOS33} [get_ports pulp_jtag_trst_n]
set_property -dict {PACKAGE_PIN B10 IOSTANDARD LVCMOS33} [get_ports pulp_uart_tx_pad]
set_property -dict {PACKAGE_PIN E12 IOSTANDARD LVCMOS33} [get_ports pulp_jtag_tck]
set_property -dict {PACKAGE_PIN D11 IOSTANDARD LVCMOS33} [get_ports pulp_uart_rx_pad]
set_property -dict {PACKAGE_PIN B11 IOSTANDARD LVCMOS33} [get_ports pulp_reset_n]

set_property PULLUP true [get_ports {pulp_reset_n pulp_jtag_trst_n pulp_jtag_tms pulp_jtag_tdi pulp_uart_rx_pad}]
set_property PULLDOWN true [get_ports pulp_jtag_tck]
set_property SLEW SLOW [get_ports {pulp_jtag_tdo pulp_uart_tx_pad}]
set_property DRIVE 8 [get_ports {pulp_jtag_tdo pulp_uart_tx_pad}]

# Initial off-board JTAG contract: TCK <= 1 MHz, data budget <= 20 ns.
create_clock -name pulp_jtag_clk -period 1000.000 [get_ports pulp_jtag_tck]
set_input_delay -clock pulp_jtag_clk -clock_fall -max 20.000 [get_ports {pulp_jtag_tms pulp_jtag_tdi}]
set_input_delay -clock pulp_jtag_clk -clock_fall -min 0.000 [get_ports {pulp_jtag_tms pulp_jtag_tdi}]
set_output_delay -clock pulp_jtag_clk -max 20.000 [get_ports pulp_jtag_tdo]
set_output_delay -clock pulp_jtag_clk -min 0.000 [get_ports pulp_jtag_tdo]

# Asynchronous ports: bound propagation without assigning a fictional I/O clock.
# Recovery/removal after the on-chip reset synchronizers remains timed.
# A debugger must hold TRST inactive during transfers and release away from TCK.
set_max_delay -datapath_only 20.000 -from [get_ports pulp_reset_n]
set_max_delay -datapath_only 20.000 -from [get_ports pulp_jtag_trst_n]
# UART baud contract for initial bring-up: 115200; these 62.5 ns budgets are
# conservative data propagation bounds, not a synchronous external interface.
set_max_delay -datapath_only 62.500 -from [get_ports pulp_uart_rx_pad]
set_max_delay -datapath_only 62.500 -to [get_ports pulp_uart_tx_pad]
set_property BITSTREAM.CONFIG.OVERTEMPSHUTDOWN ENABLE [current_design]
