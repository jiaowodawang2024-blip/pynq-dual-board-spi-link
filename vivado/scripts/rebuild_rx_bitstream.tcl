set project_path "E:/Xilinx/spi_link_rx_top/spi_link_rx_top/spi_link_rx_top.xpr"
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

open_project $project_path

set updated_ila_count 0
foreach ip [get_ips -quiet *ila*] {
    if {![catch {set_property -dict [list CONFIG.C_DATA_DEPTH $ila_depth] $ip}]} {
        set depth [get_property CONFIG.C_DATA_DEPTH $ip]
        if {[expr {int($depth) != int($ila_depth)}]} {
            error "$ip C_DATA_DEPTH is $depth, expected $ila_depth"
        }
        incr updated_ila_count
    }
}
if {$updated_ila_count != 0} {
    puts "INFO: Set $updated_ila_count RX ILA IP(s) to C_DATA_DEPTH=$ila_depth"
    generate_target all [get_ips -quiet *ila*]
}

set bd_file [get_files -quiet "*/rx_pynq_bd.bd"]
if {[llength $bd_file] != 0} {
    open_bd_design [lindex $bd_file 0]
    set module_cell [get_bd_cells -quiet pynq_spi_link_rx_top_0]
    if {[llength $module_cell] != 1} {
        error "Cannot find pynq_spi_link_rx_top_0 in rx_pynq_bd"
    }
    force_rx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
    validate_bd_design
    assert_rx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
    save_bd_design
    generate_target all [lindex $bd_file 0]
}

update_compile_order -fileset sources_1

puts "INFO: Resetting RX runs"
if {[llength [get_runs -quiet synth_1]] != 0} {
    reset_run synth_1
}
if {[llength [get_runs -quiet impl_1]] != 0} {
    reset_run impl_1
}

puts "INFO: Launching RX synthesis"
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set synth_status [get_property STATUS [get_runs synth_1]]
puts "INFO: synth_1 status: $synth_status"
if {[string first "synth_design Complete" $synth_status] < 0} {
    error "RX synth_1 did not complete successfully"
}

puts "INFO: Launching RX implementation through bitstream"
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
set impl_status [get_property STATUS [get_runs impl_1]]
puts "INFO: impl_1 status: $impl_status"
if {[string first "write_bitstream Complete" $impl_status] < 0} {
    error "RX impl_1 did not complete write_bitstream successfully"
}

puts "INFO: RX bitstream build complete"
puts "INFO: Bitstream should be under E:/Xilinx/spi_link_rx_top/spi_link_rx_top/spi_link_rx_top.runs/impl_1/"

close_project
