# PYNQ-Z2 constraints for rx_dual_dma_pynq_bd_wrapper.
#
# Lane0 keeps the existing Arduino direct SPI pins.
# Lane1 uses Arduino GPIO[0..3] from the PYNQ-Z2 base.xdc:
#   GPIO[0]=T14, GPIO[1]=U12, GPIO[2]=U13, GPIO[3]=V13.
#
# Suggested wiring for the second TX board:
#   TX spi_cs_n(F16)  -> RX lane1 spi1_cs_n(T14)
#   TX spi_sclk(H15)  -> RX lane1 spi1_sclk(U12)
#   TX spi_mosi(T12)  -> RX lane1 spi1_mosi(U13)
#   TX spi_miso(W15)  <- RX lane1 spi1_miso(V13)

## Lane0: Arduino direct SPI
set_property PACKAGE_PIN F16 [get_ports spi0_cs_n_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi0_cs_n_0]

set_property PACKAGE_PIN H15 [get_ports spi0_sclk_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi0_sclk_0]

set_property PACKAGE_PIN T12 [get_ports spi0_mosi_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi0_mosi_0]

set_property PACKAGE_PIN W15 [get_ports spi0_miso_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi0_miso_0]
set_property DRIVE 8 [get_ports spi0_miso_0]
set_property SLEW SLOW [get_ports spi0_miso_0]

## Lane1: Arduino GPIO[0..3]
set_property PACKAGE_PIN T14 [get_ports spi1_cs_n_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi1_cs_n_0]

set_property PACKAGE_PIN U12 [get_ports spi1_sclk_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi1_sclk_0]

set_property PACKAGE_PIN U13 [get_ports spi1_mosi_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi1_mosi_0]

set_property PACKAGE_PIN V13 [get_ports spi1_miso_0]
set_property IOSTANDARD LVCMOS33 [get_ports spi1_miso_0]
set_property DRIVE 8 [get_ports spi1_miso_0]
set_property SLEW SLOW [get_ports spi1_miso_0]

## Board LEDs for quick RX status debug
set_property PACKAGE_PIN R14 [get_ports led_capture_active_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_capture_active_0]
set_property DRIVE 8 [get_ports led_capture_active_0]
set_property SLEW SLOW [get_ports led_capture_active_0]

set_property PACKAGE_PIN P14 [get_ports led_capture_done_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_capture_done_0]
set_property DRIVE 8 [get_ports led_capture_done_0]
set_property SLEW SLOW [get_ports led_capture_done_0]

set_property PACKAGE_PIN N16 [get_ports led_lane0_active_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_lane0_active_0]
set_property DRIVE 8 [get_ports led_lane0_active_0]
set_property SLEW SLOW [get_ports led_lane0_active_0]

set_property PACKAGE_PIN M14 [get_ports led_lane1_active_0]
set_property IOSTANDARD LVCMOS33 [get_ports led_lane1_active_0]
set_property DRIVE 8 [get_ports led_lane1_active_0]
set_property SLEW SLOW [get_ports led_lane1_active_0]
