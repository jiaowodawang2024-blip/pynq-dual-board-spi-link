set project_path "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.xpr"
set bd_name "tx_pynq_bd"
set module_cell "pynq_spi_link_tx_top_0"
set core_clk_mhz 200.0
set core_clk_hz 200000000
set report_dir "E:/Xilinx/scripts/tryrun_tx_fixed_div_200_20260624_183413"
set rtl_dir "E:/Xilinx/rtl"
file mkdir $report_dir

proc assert_file_contains {path needle} {
    if {![file exists $path]} {
        error "Required RTL file not found: $path"
    }
    set fp [open $path r]
    set text [read $fp]
    close $fp
    if {[string first $needle $text] < 0} {
        error "RTL fixed-divider check failed: missing '$needle' in $path"
    }
}

puts "INFO: Checking E:/Xilinx/rtl fixed-divider RTL markers"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] "FIXED_SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] ".clock_div(16'h0000)"
assert_file_contains [file join $rtl_dir spi_link_tx_fifo_auto_top.v] "module spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir pynq_spi_link_tx_top.v] "spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "parameter \[15:0\] SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "FIXED_DIV"
assert_file_contains [file join $rtl_dir simple_reg_if.v] "FIXED_SPI_CLOCK_DIV"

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
        ila_tx_pins/clk \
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

open_project $project_path

set bd_file [get_files -quiet "*/${bd_name}.bd"]
if {[llength $bd_file] == 0} {
    error "Cannot find ${bd_name}.bd in project"
}

open_bd_design $bd_file
force_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz

set cell [get_bd_cells -quiet $module_cell]
if {[llength $cell] == 0} {
    error "Cannot find BD cell ${module_cell}"
}

puts "INFO: Updating module reference ${module_cell}"
if {[catch {update_module_reference $cell} update_result]} {
    puts "WARNING: update_module_reference failed or is not required: $update_result"
} else {
    puts "INFO: update_module_reference result: $update_result"
}
validate_bd_design
assert_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
save_bd_design

puts "INFO: Generating BD output products"
generate_target all $bd_file
export_ip_user_files -of_objects $bd_file -no_script -sync -force -quiet
update_compile_order -fileset sources_1

set ooc_runs [list]
foreach run [get_runs -quiet *pynq_spi_link_tx_top*] {
    if {[string first "synth" [get_property NAME $run]] >= 0} {
        lappend ooc_runs $run
    }
}
puts "INFO: TX module-ref/OOC synth runs: $ooc_runs"
foreach run $ooc_runs {
    catch {reset_run $run}
}
foreach run $ooc_runs {
    puts "INFO: Launching OOC run $run"
    launch_runs $run -jobs 8
}
foreach run $ooc_runs {
    wait_on_run $run
    set status [get_property STATUS $run]
    puts "INFO: $run status: $status"
    if {[string first "synth_design Complete" $status] < 0} {
        error "$run did not complete successfully"
    }
}

puts "INFO: Resetting top runs"
if {[llength [get_runs -quiet synth_1]] != 0} {
    reset_run synth_1
}
if {[llength [get_runs -quiet impl_1]] != 0} {
    reset_run impl_1
}

puts "INFO: Launching synthesis"
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set synth_status [get_property STATUS [get_runs synth_1]]
puts "INFO: synth_1 status: $synth_status"
if {[string first "synth_design Complete" $synth_status] < 0} {
    error "synth_1 did not complete successfully"
}

puts "INFO: Opening synthesized FIFO-only design"
open_run synth_1 -name synth_1
set unresolved {}
foreach bb [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}] {
    if {[file tail $bb] ne "dbg_hub" && [get_property REF_NAME $bb] ne "dbg_hub"} {
        lappend unresolved $bb
    }
}
if {[llength $unresolved] != 0} {
    error "Unresolved black boxes in FIFO-only synthesized design: $unresolved"
}
foreach absent_ref [list tx_packet_builder tx_test_pattern_gen spi_link_tx_top] {
    set cells [get_cells -quiet -hier -filter "REF_NAME == $absent_ref"]
    if {[llength $cells] != 0} {
        error "FIFO-only synthesized design unexpectedly contains $absent_ref cells: $cells"
    }
}

puts "INFO: Running custom implementation"
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force [file join $report_dir tx_pynq_bd_wrapper_routed.dcp]
write_debug_probes -force [file join $report_dir tx_pynq_bd_wrapper.ltx]
write_bitstream -force [file join $report_dir tx_pynq_bd_wrapper.bit]
report_timing_summary -delay_type max -report_unconstrained -check_timing_verbose \
    -file [file join $report_dir tx_pynq_bd_wrapper_timing_summary_routed.rpt]
report_timing -delay_type max -sort_by group -max_paths 20 -nworst 1 \
    -file [file join $report_dir tx_pynq_bd_wrapper_worst20_setup.rpt]
report_route_status -file [file join $report_dir tx_pynq_bd_wrapper_route_status.rpt]
report_utilization -file [file join $report_dir tx_pynq_bd_wrapper_utilization_placed.rpt]
report_clocks -file [file join $report_dir tx_pynq_bd_wrapper_clocks.rpt]
puts "INFO: TX fixed-divider 200 MHz timing-only try-run reports written to $report_dir"

close_project
