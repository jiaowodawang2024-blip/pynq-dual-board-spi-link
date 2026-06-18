# PYNQ-Z2 constraints for rx_pynq_bd_wrapper.
#
# The Zynq PS DDR/FIXED_IO pins and PS FCLK are handled by the block design.
# This file constrains only the PL-side SPI pins and status LEDs exported from
# pynq_spi_link_rx_top.

## Arduino header SPI-style link pins
## RX F16 spi_cs_n <- TX F16 spi_cs_n
set_property PACKAGE_PIN F16 [get_ports spi_cs_n_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi_cs_n_0]

## RX H15 spi_sclk <- TX H15 spi_sclk
set_property PACKAGE_PIN H15 [get_ports spi_sclk_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi_sclk_0]

## RX T12 spi_mosi <- TX T12 spi_mosi
set_property PACKAGE_PIN T12 [get_ports spi_mosi_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi_mosi_0]

## RX W15 spi_miso -> TX W15 spi_miso
set_property PACKAGE_PIN W15 [get_ports spi_miso_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi_miso_0]
set_property DRIVE 8 [get_ports spi_miso_0]
set_property SLEW SLOW [get_ports spi_miso_0]

## Board LEDs for quick RX status debug
set_property PACKAGE_PIN R14 [get_ports led_rx_active_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_rx_active_0]
set_property DRIVE 8 [get_ports led_rx_active_0]
set_property SLEW SLOW [get_ports led_rx_active_0]

set_property PACKAGE_PIN P14 [get_ports led_packet_pending_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_packet_pending_0]
set_property DRIVE 8 [get_ports led_packet_pending_0]
set_property SLEW SLOW [get_ports led_packet_pending_0]

set_property PACKAGE_PIN N16 [get_ports led_response_valid_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_response_valid_0]
set_property DRIVE 8 [get_ports led_response_valid_0]
set_property SLEW SLOW [get_ports led_response_valid_0]

set_property PACKAGE_PIN M14 [get_ports led_error_seen_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_error_seen_0]
set_property DRIVE 8 [get_ports led_error_seen_0]
set_property SLEW SLOW [get_ports led_error_seen_0]
