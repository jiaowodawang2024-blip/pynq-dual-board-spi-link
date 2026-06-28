set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join $repo_root build/vivado/tx]]
set core_clk_mhz 200.0
set core_clk_hz 200000000
set old_bd_ila "ila_tx_pins"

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

proc force_tx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
    set ps [get_bd_cells -quiet processing_system7_0]
    if {[llength $ps] != 1} {
        error "Cannot find processing_system7_0 in TX BD"
    }
    set_property -dict [list \
        CONFIG.PCW_USE_M_AXI_GP0 {1} \
        CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $core_clk_mhz \
    ] $ps

    set clock_objects [list]
    foreach pin_name [list \
        processing_system7_0/M_AXI_GP0_ACLK \
        ps7_0_axi_periph/ACLK \
        ps7_0_axi_periph/S00_ACLK \
        ps7_0_axi_periph/M00_ACLK \
        rst_ps7_0_50M/slowest_sync_clk \
        ${module_cell}/S_AXI_ACLK \
    ] {
        foreach pin [get_bd_pins -quiet $pin_name] {
            lappend clock_objects $pin
        }
    }
    foreach intf_name [list \
        processing_system7_0/M_AXI_GP0 \
        ps7_0_axi_periph/S00_AXI \
        ps7_0_axi_periph/M00_AXI \
        ${module_cell}/S_AXI \
    ] {
        foreach intf [get_bd_intf_pins -quiet $intf_name] {
            lappend clock_objects $intf
        }
    }
    set_freq_hz_if_present $clock_objects $core_clk_hz
}

proc remove_tx_bd_debug_ila {old_bd_ila} {
    set old_ila_cell [get_bd_cells -quiet $old_bd_ila]
    if {[llength $old_ila_cell] != 0} {
        puts "INFO: Removing timing-risk BD ILA $old_bd_ila"
        delete_bd_objs $old_ila_cell
    }
}

proc clear_debug_verilog_defines {} {
    foreach fs [get_filesets] {
        catch {set_property verilog_define {} $fs}
    }
}

proc assert_tx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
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

create_project -force spi_link_tx_top $project_dir -part xc7z020clg400-1

set rtl_files [list \
    crc16_ccitt.v \
    sync_sdp_byte_ram.v \
    simple_reg_if.v \
    spi_link_tx_fifo_auto_top.v \
    spi_link_tx_top.v \
    spi_master_phy.v \
    tx_packet_builder.v \
    tx_stat_counter.v \
    tx_test_pattern_gen.v \
    pynq_spi_link_tx_top.v \
    ila_tx_ack_stub.v \
]
foreach rtl_file $rtl_files {
    add_files -norecurse [file join $repo_root rtl $rtl_file]
}

add_files -fileset constrs_1 -norecurse \
    [file join $repo_root vivado/constraints/tx_pynq_z2.xdc]
import_files -norecurse [file join $repo_root vivado/bd/tx_pynq_bd.bd]

set bd_file [get_files -quiet "*/tx_pynq_bd.bd"]
open_bd_design $bd_file
set module_cell [get_bd_cells -quiet pynq_spi_link_tx_top_0]
if {[llength $module_cell] == 0} {
    error "Cannot find pynq_spi_link_tx_top_0 in tx_pynq_bd"
}
remove_tx_bd_debug_ila $old_bd_ila
clear_debug_verilog_defines
force_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
if {[catch {update_module_reference $module_cell} update_result]} {
    puts "INFO: Module reference already matches repository RTL: $update_result"
} else {
    puts "INFO: Updated module reference: $update_result"
}
validate_bd_design
assert_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
save_bd_design
generate_target all $bd_file

set wrapper [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper
set_property top tx_pynq_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "INFO: TX project created at $project_dir"
