set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join [file dirname $repo_root] rxddma_axu4evp_bld]]
set project_name rxddma_axu4evp
set part_name xczu4ev-sfvc784-1-i
set core_clk_mhz 200.0
# ZynqMP PS clocking reports 199998001 Hz for a requested 200.0 MHz PL0 clock.
set core_clk_hz 199998001

if {[info exists ::env(RX_AXU4EVP_PROJECT_DIR)]} {
    set project_dir [file normalize $::env(RX_AXU4EVP_PROJECT_DIR)]
}
if {[info exists ::env(AXU4EVP_FMC_PINMAP_TCL)]} {
    set fmc_pinmap_file [file normalize $::env(AXU4EVP_FMC_PINMAP_TCL)]
} else {
    set fmc_pinmap_file [file join $repo_root vivado/constraints/rx_dual_dma_axu4evp_fmc_pins.tcl]
}

proc set_freq_hz_if_present {objects hz} {
    foreach obj $objects {
        if {[llength $obj] == 0} {
            continue
        }
        catch {set_property CONFIG.FREQ_HZ $hz $obj}
        catch {set_property FREQ_HZ $hz $obj}
    }
}

proc set_ps_property_if_present {cell prop value} {
    set props [list_property $cell]
    if {[lsearch -exact $props $prop] >= 0} {
        set_property $prop $value $cell
        return 1
    }
    puts "WARNING: PS property $prop is not present; requested value $value was not applied"
    return 0
}

proc require_bd_pin {pin_name} {
    set pin [get_bd_pins -quiet $pin_name]
    if {[llength $pin] == 0} {
        error "Required BD pin is missing: $pin_name"
    }
    return $pin
}

proc require_bd_intf_pin {pin_name} {
    set pin [get_bd_intf_pins -quiet $pin_name]
    if {[llength $pin] == 0} {
        error "Required BD interface pin is missing: $pin_name"
    }
    return $pin
}

proc connect_if_present_to_net {net_pin pin_name} {
    set pin [get_bd_pins -quiet $pin_name]
    if {[llength $pin] == 0} {
        puts "INFO: Optional BD pin not present, skipping clock/reset connection: $pin_name"
    } else {
        connect_bd_net $net_pin $pin
    }
}

proc make_named_external {pin_name port_name} {
    set pin [require_bd_pin $pin_name]
    set dir [get_property DIR $pin]
    set ext_port [create_bd_port -dir $dir $port_name]
    connect_bd_net $pin $ext_port
    return $ext_port
}

proc find_addr_seg_by_patterns {patterns label} {
    foreach pattern $patterns {
        set segs [get_bd_addr_segs -quiet $pattern]
        if {[llength $segs] != 0} {
            return [lindex $segs 0]
        }
    }
    set all [get_bd_addr_segs -quiet]
    error "Could not find address segment for $label. Available segments: $all"
}

proc set_addr_seg {patterns offset range label} {
    set seg [find_addr_seg_by_patterns $patterns $label]
    set_property offset $offset $seg
    set_property range $range $seg
    puts "INFO: $label address segment $seg -> offset $offset range $range"
}

proc validate_axu4evp_fmc_pinmap {pinmap_file} {
    if {![file exists $pinmap_file]} {
        error "Missing AXU4EVP FMC pin map: $pinmap_file. Copy vivado/constraints/rx_dual_dma_axu4evp_fmc_pins.example.tcl to rx_dual_dma_axu4evp_fmc_pins.tcl and fill in confirmed sfvc784 PACKAGE_PIN/IOSTANDARD values."
    }
    source $pinmap_file
    foreach var_name [list \
        AXU4EVP_FMC_IOSTANDARD \
        AXU4EVP_FMC_LA20_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA19_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA32_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA33_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA01_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA06_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA05_P_PACKAGE_PIN \
        AXU4EVP_FMC_LA10_P_PACKAGE_PIN] {
        if {![info exists $var_name]} {
            error "AXU4EVP FMC pin-map variable $var_name is missing or not filled in"
        }
        set value [set $var_name]
        if {$value eq "" || $value eq "__REPLACE_ME__"} {
            error "AXU4EVP FMC pin-map variable $var_name is missing or not filled in"
        }
    }
    puts "INFO: AXU4EVP FMC pin map validated: $pinmap_file"
}

if {[llength [get_parts -quiet $part_name]] == 0} {
    puts "ERROR: Vivado cannot find part $part_name."
    puts "Install Vivado 2020.1 Zynq UltraScale+ EV device support, then rerun this script."
    return 1
}
validate_axu4evp_fmc_pinmap $fmc_pinmap_file

file mkdir $project_dir
create_project -force $project_name $project_dir -part $part_name
set_property target_language Verilog [current_project]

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
    [file join $repo_root vivado/constraints/rx_dual_dma_axu4evp_fmc.xdc]
update_compile_order -fileset sources_1

create_bd_design rx_dma_bd

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.3 zynq_ultra_ps_e_0]
set_property -dict [list \
    CONFIG.PSU_DDR_RAM_LOWADDR_OFFSET {0x80000000} \
    CONFIG.PSU_DDR_RAM_HIGHADDR {0xFFFFFFFF} \
    CONFIG.PSU_DDR_RAM_HIGHADDR_OFFSET {0x800000000} \
    CONFIG.PSU__USE__M_AXI_GP0 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {1} \
    CONFIG.PSU__USE__S_AXI_GP0 {1} \
    CONFIG.PSU__USE__S_AXI_GP2 {0} \
    CONFIG.PSU__MAXIGP0__DATA_WIDTH {32} \
    CONFIG.PSU__SAXIGP0__DATA_WIDTH {128} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__FPGA_PL1_ENABLE {0} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ $core_clk_mhz \
] $ps

set rst_core [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_core]
set rst_dma [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_dma]
set rx [create_bd_cell -type module -reference pynq_spi_link_rx_dual_dma_top rxwrap]
catch {set_property CONFIG.ASSOCIATED_BUSIF {S_AXI:M_AXIS} [get_bd_pins rxwrap/S_AXI_ACLK]}
catch {set_property CONFIG.FREQ_HZ $core_clk_hz [get_bd_intf_pins rxwrap/M_AXIS]}
catch {set_property FREQ_HZ $core_clk_hz [get_bd_intf_pins rxwrap/M_AXIS]}

set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0]
set_property -dict [list \
    CONFIG.c_include_mm2s {0} \
    CONFIG.c_include_s2mm {1} \
    CONFIG.c_sg_include_stscntrl_strm {0} \
    CONFIG.c_include_sg {0} \
    CONFIG.c_sg_length_width {23} \
    CONFIG.c_s2mm_burst_size {16} \
    CONFIG.c_m_axi_s2mm_data_width {32} \
    CONFIG.c_s_axis_s2mm_tdata_width {32} \
    CONFIG.c_addr_width {32} \
] $dma

set axis_cc [create_bd_cell -type ip -vlnv xilinx.com:ip:axis_clock_converter:1.1 axis_cc]
set dma_ctrl_cc [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_clock_converter:2.1 dma_ctrl_cc]
set axi_ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_ctrl]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] $axi_ctrl
set axi_hp [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_hpc0]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $axi_hp

set core_clk [require_bd_pin zynq_ultra_ps_e_0/pl_clk0]
# Keep DMA/HPC0 on PL0 because the packaged BOOT.BIN reuses the PRBS demo
# boot chain, which is known to initialize PL0 but not a custom PL1 clock.
set dma_clk $core_clk
set ps_reset [require_bd_pin zynq_ultra_ps_e_0/pl_resetn0]

connect_bd_net $core_clk [get_bd_pins rst_core/slowest_sync_clk]
connect_bd_net $dma_clk [get_bd_pins rst_dma/slowest_sync_clk]
connect_bd_net $ps_reset [get_bd_pins rst_core/ext_reset_in]
connect_bd_net $ps_reset [get_bd_pins rst_dma/ext_reset_in]

foreach pin [list \
    zynq_ultra_ps_e_0/maxihpm0_lpd_aclk \
    rxwrap/S_AXI_ACLK \
    smartconnect_ctrl/aclk \
    dma_ctrl_cc/s_axi_aclk \
    axis_cc/s_axis_aclk] {
    connect_bd_net $core_clk [require_bd_pin $pin]
}
foreach pin [list \
    zynq_ultra_ps_e_0/saxihpc0_fpd_aclk \
    axi_dma_0/s_axi_lite_aclk \
    axi_dma_0/m_axi_s2mm_aclk \
    dma_ctrl_cc/m_axi_aclk \
    axis_cc/m_axis_aclk \
    smartconnect_hpc0/aclk] {
    connect_bd_net $dma_clk [require_bd_pin $pin]
}
connect_if_present_to_net $dma_clk axi_dma_0/s_axis_s2mm_aclk

foreach pin [list \
    rxwrap/S_AXI_ARESETN \
    smartconnect_ctrl/aresetn \
    dma_ctrl_cc/s_axi_aresetn \
    axis_cc/s_axis_aresetn] {
    connect_bd_net [get_bd_pins rst_core/peripheral_aresetn] [require_bd_pin $pin]
}
foreach pin [list \
    axi_dma_0/axi_resetn \
    dma_ctrl_cc/m_axi_aresetn \
    axis_cc/m_axis_aresetn \
    smartconnect_hpc0/aresetn] {
    connect_bd_net [get_bd_pins rst_dma/peripheral_aresetn] [require_bd_pin $pin]
}

connect_bd_intf_net [require_bd_intf_pin zynq_ultra_ps_e_0/M_AXI_HPM0_LPD] [require_bd_intf_pin smartconnect_ctrl/S00_AXI]
connect_bd_intf_net [require_bd_intf_pin smartconnect_ctrl/M00_AXI] [require_bd_intf_pin rxwrap/S_AXI]
connect_bd_intf_net [require_bd_intf_pin smartconnect_ctrl/M01_AXI] [require_bd_intf_pin dma_ctrl_cc/S_AXI]
connect_bd_intf_net [require_bd_intf_pin dma_ctrl_cc/M_AXI] [require_bd_intf_pin axi_dma_0/S_AXI_LITE]
connect_bd_intf_net [require_bd_intf_pin rxwrap/M_AXIS] [require_bd_intf_pin axis_cc/S_AXIS]
connect_bd_intf_net [require_bd_intf_pin axis_cc/M_AXIS] [require_bd_intf_pin axi_dma_0/S_AXIS_S2MM]
connect_bd_intf_net [require_bd_intf_pin axi_dma_0/M_AXI_S2MM] [require_bd_intf_pin smartconnect_hpc0/S00_AXI]
connect_bd_intf_net [require_bd_intf_pin smartconnect_hpc0/M00_AXI] [require_bd_intf_pin zynq_ultra_ps_e_0/S_AXI_HPC0_FPD]

make_named_external rxwrap/spi0_cs_n spi0_cs_n
make_named_external rxwrap/spi0_sclk spi0_sclk
make_named_external rxwrap/spi0_mosi spi0_mosi
make_named_external rxwrap/spi0_miso spi0_miso
make_named_external rxwrap/spi1_cs_n spi1_cs_n
make_named_external rxwrap/spi1_sclk spi1_sclk
make_named_external rxwrap/spi1_mosi spi1_mosi
make_named_external rxwrap/spi1_miso spi1_miso

assign_bd_address
set_addr_seg [list \
    zynq_ultra_ps_e_0/Data/SEG_axi_dma_0_Reg \
    */SEG_axi_dma_0_Reg] 0x80000000 64K "AXI DMA S2MM control"
set_addr_seg [list \
    zynq_ultra_ps_e_0/Data/SEG_rxwrap_Reg \
    zynq_ultra_ps_e_0/Data/SEG_rxwrap_reg0 \
    */SEG_rxwrap_Reg \
    */SEG_rxwrap_reg0] 0x80010000 64K "Dual SPI RX control"

set core_clock_objects [list]
foreach pin_name [list \
    zynq_ultra_ps_e_0/maxihpm0_lpd_aclk \
    rxwrap/S_AXI_ACLK \
    smartconnect_ctrl/aclk \
    dma_ctrl_cc/s_axi_aclk \
    axis_cc/s_axis_aclk] {
    foreach pin [get_bd_pins -quiet $pin_name] {
        lappend core_clock_objects $pin
    }
}
foreach intf_name [list rxwrap/M_AXIS dma_ctrl_cc/S_AXI] {
    foreach intf [get_bd_intf_pins -quiet $intf_name] {
        lappend core_clock_objects $intf
    }
}
set dma_clock_objects [list]
foreach pin_name [list \
    zynq_ultra_ps_e_0/saxihpc0_fpd_aclk \
    axi_dma_0/s_axi_lite_aclk \
    axi_dma_0/m_axi_s2mm_aclk \
    axi_dma_0/s_axis_s2mm_aclk \
    dma_ctrl_cc/m_axi_aclk \
    axis_cc/m_axis_aclk \
    smartconnect_hpc0/aclk] {
    foreach pin [get_bd_pins -quiet $pin_name] {
        lappend dma_clock_objects $pin
    }
}
foreach intf_name [list \
    axi_dma_0/S_AXIS_S2MM \
    axi_dma_0/M_AXI_S2MM \
    axis_cc/M_AXIS \
    smartconnect_hpc0/S00_AXI \
    smartconnect_hpc0/M00_AXI \
    dma_ctrl_cc/M_AXI] {
    foreach intf [get_bd_intf_pins -quiet $intf_name] {
        lappend dma_clock_objects $intf
    }
}
# ZynqMP PS and IP Integrator propagate FREQ_HZ for these connected clocks.
# Forcing it here on Vivado 2020.1 emits read-only property critical warnings.

validate_bd_design
save_bd_design
generate_target all [get_files rx_dma_bd.bd]

set bd_obj [get_files [file join $project_dir $project_name.srcs sources_1 bd rx_dma_bd rx_dma_bd.bd]]
set_property synth_checkpoint_mode None $bd_obj
set wrapper_file [make_wrapper -files $bd_obj -top]
add_files -norecurse $wrapper_file
set_property top rx_dma_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "INFO: RX dual DMA AXU4EVP project created at $project_dir"
puts "INFO: AXU4EVP PS M_AXI_HPM0_LPD controls AXI DMA at 0x80000000 and RX at 0x80010000"
puts "INFO: AXU4EVP PS S_AXI_HPC0_FPD receives DMA writes; AXI DMA length width is 23"
puts "INFO: RX/SPI core clock ${core_clk_mhz} MHz; AXI DMA/HPC0 use the same PL0 clock for boot-chain compatibility"
