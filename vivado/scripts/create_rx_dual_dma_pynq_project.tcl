set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join [file dirname $repo_root] rxddma_bld]]
set core_clk_mhz 200.0
set core_clk_hz 200000000
set dma_clk_mhz 142.857132
set dma_clk_hz 142857132

proc set_freq_hz_if_present {objects hz} {
    foreach obj $objects {
        if {[llength $obj] == 0} {
            continue
        }
        catch {set_property CONFIG.FREQ_HZ $hz $obj}
        catch {set_property FREQ_HZ $hz $obj}
    }
}

create_project -force rxddma $project_dir -part xc7z020clg400-1
set_property board_part tul.com.tw:pynq-z2:part0:1.0 [current_project]

set rtl_files [list \
    crc16_ccitt.v \
    rx_crc_checker.v \
    rx_packet_parser.v \
    rx_pattern_checker.v \
    spi_slave_phy.v \
    spi_link_rx_lane.v \
    rx_dual_packet_arbiter.v \
    spi_link_rx_dual_top.v \
    pynq_spi_link_rx_dual_dma_top.v \
]
foreach rtl_file $rtl_files {
    add_files -norecurse [file join $repo_root rtl $rtl_file]
}

add_files -fileset constrs_1 -norecurse \
    [file join $repo_root vivado/constraints/rx_dual_dma_pynq_overlay.xdc]

create_bd_design rx_dma_bd

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} \
    $ps
set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_EN_CLK1_PORT {1} \
    CONFIG.PCW_EN_RST1_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $core_clk_mhz \
    CONFIG.PCW_FPGA1_PERIPHERAL_FREQMHZ $dma_clk_mhz \
    CONFIG.PCW_M_AXI_GP0_FREQMHZ $core_clk_mhz \
    CONFIG.PCW_S_AXI_HP0_FREQMHZ $dma_clk_mhz \
] $ps

set rx [create_bd_cell -type module -reference pynq_spi_link_rx_dual_dma_top rxwrap]
catch {set_property CONFIG.ASSOCIATED_BUSIF {S_AXI:M_AXIS} [get_bd_pins rxwrap/S_AXI_ACLK]}
catch {set_property CONFIG.FREQ_HZ $core_clk_hz [get_bd_intf_pins rxwrap/M_AXIS]}
catch {set_property FREQ_HZ $core_clk_hz [get_bd_intf_pins rxwrap/M_AXIS]}
set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0]
set axis_cc [create_bd_cell -type ip -vlnv xilinx.com:ip:axis_clock_converter:1.1 axis_cc]
set dma_ctrl_cc [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_clock_converter:2.1 dma_ctrl_cc]
set hp0_pc [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_protocol_converter:2.1 hp0_pc]
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_include_mm2s {0} \
    CONFIG.c_include_s2mm {1} \
    CONFIG.c_s2mm_burst_size {16} \
    CONFIG.c_m_axi_s2mm_data_width {64} \
    CONFIG.c_s2mm_include_dre {0} \
    CONFIG.c_s2mm_length_width {23} \
] $dma

set axi_ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_ctrl]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] $axi_ctrl

connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins processing_system7_0/M_AXI_GP0_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins processing_system7_0/S_AXI_HP0_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_ctrl/ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_ctrl/S00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_ctrl/M00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_ctrl/M01_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins rxwrap/S_AXI_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins dma_ctrl_cc/s_axi_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins dma_ctrl_cc/m_axi_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins axi_dma_0/s_axi_lite_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins axi_dma_0/m_axi_s2mm_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axis_cc/s_axis_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins axis_cc/m_axis_aclk]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK1] [get_bd_pins hp0_pc/aclk]

connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_ctrl/ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_ctrl/S00_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_ctrl/M00_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_ctrl/M01_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins rxwrap/S_AXI_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axis_cc/s_axis_aresetn]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins dma_ctrl_cc/s_axi_aresetn]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET1_N] [get_bd_pins axis_cc/m_axis_aresetn]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET1_N] [get_bd_pins axi_dma_0/axi_resetn]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET1_N] [get_bd_pins dma_ctrl_cc/m_axi_aresetn]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET1_N] [get_bd_pins hp0_pc/aresetn]

connect_bd_intf_net [get_bd_intf_pins processing_system7_0/M_AXI_GP0] [get_bd_intf_pins axi_ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_ctrl/M00_AXI] [get_bd_intf_pins rxwrap/S_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_ctrl/M01_AXI] [get_bd_intf_pins dma_ctrl_cc/S_AXI]
connect_bd_intf_net [get_bd_intf_pins dma_ctrl_cc/M_AXI] [get_bd_intf_pins axi_dma_0/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins rxwrap/M_AXIS] [get_bd_intf_pins axis_cc/S_AXIS]
connect_bd_intf_net [get_bd_intf_pins axis_cc/M_AXIS] [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_S2MM] [get_bd_intf_pins hp0_pc/S_AXI]
connect_bd_intf_net [get_bd_intf_pins hp0_pc/M_AXI] [get_bd_intf_pins processing_system7_0/S_AXI_HP0]

make_bd_pins_external [get_bd_pins rxwrap/spi0_cs_n]
make_bd_pins_external [get_bd_pins rxwrap/spi0_sclk]
make_bd_pins_external [get_bd_pins rxwrap/spi0_mosi]
make_bd_pins_external [get_bd_pins rxwrap/spi0_miso]
make_bd_pins_external [get_bd_pins rxwrap/spi1_cs_n]
make_bd_pins_external [get_bd_pins rxwrap/spi1_sclk]
make_bd_pins_external [get_bd_pins rxwrap/spi1_mosi]
make_bd_pins_external [get_bd_pins rxwrap/spi1_miso]
make_bd_pins_external [get_bd_pins rxwrap/led_capture_active]
make_bd_pins_external [get_bd_pins rxwrap/led_capture_done]
make_bd_pins_external [get_bd_pins rxwrap/led_lane0_active]
make_bd_pins_external [get_bd_pins rxwrap/led_lane1_active]

assign_bd_address
set rx_segs [get_bd_addr_segs -quiet processing_system7_0/Data/SEG_rxwrap_Reg]
if {[llength $rx_segs] != 0} {
    set_property offset 0x40000000 $rx_segs
    set_property range 64K $rx_segs
}
set dma_segs [get_bd_addr_segs -quiet processing_system7_0/Data/SEG_axi_dma_0_Reg]
if {[llength $dma_segs] != 0} {
    set_property offset 0x40400000 $dma_segs
    set_property range 64K $dma_segs
}

set core_clock_objects [list]
foreach pin_name [list \
    processing_system7_0/M_AXI_GP0_ACLK \
    rxwrap/S_AXI_ACLK \
    dma_ctrl_cc/s_axi_aclk \
    axis_cc/s_axis_aclk \
] {
    foreach pin [get_bd_pins -quiet $pin_name] {
        lappend core_clock_objects $pin
    }
}
foreach intf_name [list \
    rxwrap/M_AXIS \
    dma_ctrl_cc/S_AXI \
] {
    foreach intf [get_bd_intf_pins -quiet $intf_name] {
        lappend core_clock_objects $intf
    }
}
set dma_clock_objects [list]
foreach pin_name [list \
    processing_system7_0/S_AXI_HP0_ACLK \
    axi_dma_0/s_axi_lite_aclk \
    axi_dma_0/m_axi_s2mm_aclk \
    dma_ctrl_cc/m_axi_aclk \
    axis_cc/m_axis_aclk \
    hp0_pc/aclk \
] {
    foreach pin [get_bd_pins -quiet $pin_name] {
        lappend dma_clock_objects $pin
    }
}
foreach intf_name [list \
    axi_dma_0/S_AXIS_S2MM \
    axi_dma_0/M_AXI_S2MM \
    axis_cc/M_AXIS \
    hp0_pc/S_AXI \
    hp0_pc/M_AXI \
    dma_ctrl_cc/M_AXI \
] {
    foreach intf [get_bd_intf_pins -quiet $intf_name] {
        lappend dma_clock_objects $intf
    }
}
set_freq_hz_if_present $core_clock_objects $core_clk_hz
set_freq_hz_if_present $dma_clock_objects $dma_clk_hz

validate_bd_design
save_bd_design
generate_target all [get_files rx_dma_bd.bd]

set wrapper [make_wrapper -files [get_files rx_dma_bd.bd] -top]
add_files -norecurse $wrapper
set_property top rx_dma_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "INFO: RX dual DMA PYNQ overlay project created at $project_dir"
puts "INFO: RX/SPI core clock ${core_clk_mhz} MHz, AXI DMA/HP0 clock ${dma_clk_mhz} MHz"
