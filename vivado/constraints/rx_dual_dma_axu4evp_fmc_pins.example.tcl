# Copy this file to rx_dual_dma_axu4evp_fmc_pins.tcl, then replace every
# __REPLACE_ME__ value with the AXU4EVP sfvc784 PACKAGE_PIN and bank voltage
# confirmed from the ALINX AXU4EVP + FMC adapter schematic.
#
# FMC wiring requested for the three-board SPI experiment:
#   lane0 J2-36 MOSI  -> FMC LA20_P
#   lane0 J2-34 CS_N  -> FMC LA19_P
#   lane0 J2-32 SCK   -> FMC LA32_P
#   lane0 J2-30 MISO  -> FMC LA33_P
#   lane1 J3-36 MOSI  -> FMC LA01_P
#   lane1 J3-34 CS_N  -> FMC LA06_P
#   lane1 J3-32 SCK   -> FMC LA05_P
#   lane1 J3-30 MISO  -> FMC LA10_P

set AXU4EVP_FMC_IOSTANDARD "__REPLACE_ME__"

set AXU4EVP_FMC_LA20_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA19_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA32_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA33_P_PACKAGE_PIN "__REPLACE_ME__"

set AXU4EVP_FMC_LA01_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA06_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA05_P_PACKAGE_PIN "__REPLACE_ME__"
set AXU4EVP_FMC_LA10_P_PACKAGE_PIN "__REPLACE_ME__"
