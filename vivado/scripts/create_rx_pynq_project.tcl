set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join $repo_root build/vivado/rx_pynq]]
set core_clk_mhz 100.0
set core_clk_hz 100000000
set ila_depth 32768

proc set_freq_hz_if_present {objects hz} {
    foreach obj $objects {
        if {[llength $obj] == 0} {
            continue
        }
        catch {set_property CONFIG.FREQ_HZ $hz $obj}
        catch {set_property FREQ_HZ $hz $obj}
    }
}

proc assert_freq_hz_if_present {label obj expected_hz} {
    if {[llength $obj] == 0} {
        error "Missing BD object for $label"
    }
    set freq_hz ""
    catch {set freq_hz [get_property CONFIG.FREQ_HZ $obj]}
    if {$freq_hz eq ""} {
        catch {set freq_hz [get_property FREQ_HZ $obj]}
    }
    if {$freq_hz ne "" && [expr {int($freq_hz) != int($expected_hz)}]} {
        error "$label FREQ_HZ is $freq_hz, expected $expected_hz"
    }
}

proc force_rx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
    set ps [get_bd_cells -quiet processing_system7_0]
    if {[llength $ps] != 1} {
        error "Cannot find processing_system7_0 in RX BD"
    }
    set_property -dict [list \
        CONFIG.PCW_USE_M_AXI_GP0 {1} \
        CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $core_clk_mhz \
    ] $ps

    set clock_objects [list]
    foreach pin_name [list \
        processing_system7_0/M_AXI_GP0_ACLK \
        axi_interconnect_0/ACLK \
        axi_interconnect_0/S00_ACLK \
        axi_interconnect_0/M00_ACLK \
        ${module_cell}/S_AXI_ACLK \
    ] {
        foreach pin [get_bd_pins -quiet $pin_name] {
            lappend clock_objects $pin
        }
    }
    foreach intf_name [list \
        processing_system7_0/M_AXI_GP0 \
        axi_interconnect_0/S00_AXI \
        axi_interconnect_0/M00_AXI \
        ${module_cell}/S_AXI \
    ] {
        foreach intf [get_bd_intf_pins -quiet $intf_name] {
            lappend clock_objects $intf
        }
    }
    set_freq_hz_if_present $clock_objects $core_clk_hz
}

proc assert_rx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
    set ps [get_bd_cells -quiet processing_system7_0]
    set ps_freq [get_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $ps]
    if {[expr {abs(double($ps_freq) - double($core_clk_mhz)) > 0.001}]} {
        error "FCLK_CLK0 is $ps_freq MHz, expected $core_clk_mhz MHz"
    }
    assert_freq_hz_if_present "${module_cell}/S_AXI_ACLK" \
        [get_bd_pins -quiet ${module_cell}/S_AXI_ACLK] $core_clk_hz
    assert_freq_hz_if_present "${module_cell}/S_AXI" \
        [get_bd_intf_pins -quiet ${module_cell}/S_AXI] $core_clk_hz
}

create_project -force spi_link_rx_pynq $project_dir -part xc7z020clg400-1
set_property board_part tul.com.tw:pynq-z2:part0:1.0 [current_project]

set rtl_files [list \
    crc16_ccitt.v \
    rx_ack_generator.v \
    rx_crc_checker.v \
    rx_packet_parser.v \
    rx_pattern_checker.v \
    rx_stat_counter.v \
    simple_reg_if.v \
    spi_link_rx_top.v \
    spi_slave_phy.v \
    pynq_spi_link_rx_top.v \
]
foreach rtl_file $rtl_files {
    add_files -norecurse [file join $repo_root rtl $rtl_file]
}

add_files -fileset constrs_1 -norecurse \
    [file join $repo_root vivado/constraints/rx_pynq_overlay.xdc]
import_files -norecurse [file join $repo_root vivado/ip/ila_0/ila_0.xci]
set ips [get_ips -quiet]
if {[llength $ips] != 0} {
    foreach ip $ips {
        if {[catch {upgrade_ip $ip} upgrade_result]} {
            puts "INFO: IP $ip does not need upgrade or cannot be upgraded: $upgrade_result"
        } else {
            puts "INFO: Upgraded IP $ip"
        }
    }
}
set ila_ip [get_ips -quiet ila_0]
if {[llength $ila_ip] != 0} {
    set_property -dict [list CONFIG.C_DATA_DEPTH $ila_depth] $ila_ip
    set depth [get_property CONFIG.C_DATA_DEPTH $ila_ip]
    if {[expr {int($depth) != int($ila_depth)}]} {
        error "$ila_ip C_DATA_DEPTH is $depth, expected $ila_depth"
    }
    generate_target all $ila_ip
}

create_bd_design rx_pynq_bd

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} \
    $ps
set_property -dict [list CONFIG.PCW_USE_M_AXI_GP0 {1} CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $core_clk_mhz] $ps

set rx [create_bd_cell -type module -reference pynq_spi_link_rx_top pynq_spi_link_rx_top_0]
set axi_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_interconnect_0]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $axi_ic

connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins processing_system7_0/M_AXI_GP0_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/S00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins axi_interconnect_0/M00_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins pynq_spi_link_rx_top_0/S_AXI_ACLK]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_interconnect_0/ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_interconnect_0/S00_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins axi_interconnect_0/M00_ARESETN]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins pynq_spi_link_rx_top_0/S_AXI_ARESETN]
connect_bd_intf_net [get_bd_intf_pins processing_system7_0/M_AXI_GP0] [get_bd_intf_pins axi_interconnect_0/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_interconnect_0/M00_AXI] [get_bd_intf_pins pynq_spi_link_rx_top_0/S_AXI]

make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/spi_cs_n]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/spi_sclk]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/spi_mosi]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/spi_miso]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/led_rx_active]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/led_packet_pending]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/led_response_valid]
make_bd_pins_external [get_bd_pins pynq_spi_link_rx_top_0/led_error_seen]

assign_bd_address
set segs [get_bd_addr_segs -quiet processing_system7_0/Data/SEG_pynq_spi_link_rx_top_0_Reg]
if {[llength $segs] != 0} {
    set_property offset 0x40000000 $segs
    set_property range 64K $segs
}

force_rx_bd_core_clock $rx $core_clk_mhz $core_clk_hz
validate_bd_design
assert_rx_bd_core_clock $rx $core_clk_mhz $core_clk_hz
save_bd_design
generate_target all [get_files rx_pynq_bd.bd]

set wrapper [make_wrapper -files [get_files rx_pynq_bd.bd] -top]
add_files -norecurse $wrapper
set_property top rx_pynq_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "INFO: RX PYNQ overlay project created at $project_dir"
