# PYNQ-Z2 constraints for fpga_rx_board_top
# Pin assignments follow the PYNQ-Z2 A.0 board definition.

## 125 MHz system clock
set_property PACKAGE_PIN H16 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 8.000 -name sys_clk [get_ports clk]

## Active-low reset: SW0. SW0=1 run, SW0=0 reset.
set_property PACKAGE_PIN M20 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]

## Arduino SPI header
set_property PACKAGE_PIN F16 [get_ports spi_cs_n]
set_property IOSTANDARD LVCMOS33 [get_ports spi_cs_n]

set_property PACKAGE_PIN H15 [get_ports spi_sclk]
set_property IOSTANDARD LVCMOS33 [get_ports spi_sclk]

set_property PACKAGE_PIN T12 [get_ports spi_mosi]
set_property IOSTANDARD LVCMOS33 [get_ports spi_mosi]

set_property PACKAGE_PIN W15 [get_ports spi_miso]
set_property IOSTANDARD LVCMOS33 [get_ports spi_miso]

## LEDs
set_property PACKAGE_PIN R14 [get_ports led_rx_active]
set_property IOSTANDARD LVCMOS33 [get_ports led_rx_active]

set_property PACKAGE_PIN P14 [get_ports led_last_ack_ok]
set_property IOSTANDARD LVCMOS33 [get_ports led_last_ack_ok]

set_property PACKAGE_PIN N16 [get_ports led_last_nack]
set_property IOSTANDARD LVCMOS33 [get_ports led_last_nack]

set_property PACKAGE_PIN M14 [get_ports led_error_seen]
set_property IOSTANDARD LVCMOS33 [get_ports led_error_seen]
