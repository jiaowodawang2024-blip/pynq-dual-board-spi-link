# AXU4EVP FMC constraints for the dual-SPI RX DMA design.
#
# Source chain:
#   AXU4EVB schematic PDF under E:/Xilinx/file
#   User FMC mapping: LAxx_P -> B65/B66_Lx_P
#   Vivado 2020.1 part query: xczu4ev-sfvc784-1-i PACKAGE_PIN/PIN_FUNC
#
# The companion rx_dual_dma_axu4evp_fmc_pins.tcl keeps the resolved pin-map
# notes, but this XDC is intentionally static because Vivado does not support
# source/proc/if-style Tcl while parsing managed XDC constraints.

# lane0 / J2
# J2-36 MOSI -> FMC_LA20_P -> B66_L2_P -> IO_L2P_T0L_N2_66
set_property PACKAGE_PIN E1 [get_ports {spi0_mosi}]
# J2-34 CS_N -> FMC_LA19_P -> B66_L3_P -> IO_L3P_T0L_N4_AD15P_66
set_property PACKAGE_PIN F2 [get_ports {spi0_cs_n}]
# J2-32 SCK -> FMC_LA32_P -> B65_L24_P -> IO_L24P_T3U_N10_PERSTN1_I2C_SDA_65
set_property PACKAGE_PIN H9 [get_ports {spi0_sclk}]
# J2-30 MISO -> FMC_LA33_P -> B66_L8_P -> IO_L8P_T1L_N2_AD5P_66
set_property PACKAGE_PIN A2 [get_ports {spi0_miso}]

# lane1 / J3
# J3-36 MOSI -> FMC_LA01_P -> B65_L13_P -> IO_L13P_T2L_N0_GC_QBC_65
set_property PACKAGE_PIN L7 [get_ports {spi1_mosi}]
# J3-34 CS_N -> FMC_LA06_P -> B65_L22_P -> IO_L22P_T3U_N6_DBC_AD0P_65
set_property PACKAGE_PIN K8 [get_ports {spi1_cs_n}]
# J3-32 SCK -> FMC_LA05_P -> B65_L20_P -> IO_L20P_T3L_N2_AD1P_65
set_property PACKAGE_PIN J6 [get_ports {spi1_sclk}]
# J3-30 MISO -> FMC_LA10_P -> B65_L6_P -> IO_L6P_T0U_N10_AD6P_65
set_property PACKAGE_PIN R6 [get_ports {spi1_miso}]

set_property IOSTANDARD LVCMOS18 [get_ports {spi0_mosi spi0_cs_n spi0_sclk spi0_miso spi1_mosi spi1_cs_n spi1_sclk spi1_miso}]
set_property DRIVE 8 [get_ports {spi0_miso spi1_miso}]
set_property SLEW SLOW [get_ports {spi0_miso spi1_miso}]

# The two TX boards generate SCK independently from the RX PL clock and from
# each other. These external SPI timing paths are validated by protocol/board
# testing, not by single-clock static timing.
set_false_path -from [get_ports {spi0_mosi spi0_cs_n spi0_sclk spi1_mosi spi1_cs_n spi1_sclk}]
set_false_path -to [get_ports {spi0_miso spi1_miso}]
