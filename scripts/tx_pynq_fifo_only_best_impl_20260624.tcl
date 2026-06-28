set project_path "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.xpr"
set bd_name "tx_pynq_bd"
set module_cell "pynq_spi_link_tx_top_0"
set core_clk_mhz 200.0
set core_clk_hz 200000000
set timestamp [clock format [clock seconds] -format "%Y%m%d_%H%M%S"]
set report_dir "E:/Xilinx/scripts/tryrun_tx_fifo_only_best_impl_${timestamp}"
set rtl_dir "E:/Xilinx/rtl"
set fifo_only_synth_dcp [file join $report_dir tx_pynq_bd_wrapper_synth_fifo_only.dcp]
set summary_csv [file join $report_dir sweep_summary.csv]
set summary_txt [file join $report_dir sweep_summary.txt]

file mkdir $report_dir
set_param general.maxThreads 8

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

proc run_place_design {directive} {
    if {$directive eq "Default"} {
        place_design
    } else {
        place_design -directive $directive
    }
}

proc run_phys_opt_design {directive} {
    if {$directive eq "None"} {
        return
    } elseif {$directive eq "Default"} {
        phys_opt_design
    } else {
        phys_opt_design -directive $directive
    }
}

proc run_route_design {directive} {
    if {$directive eq "Default"} {
        route_design
    } else {
        route_design -directive $directive
    }
}

proc parse_timing_summary {path} {
    set result [dict create wns NA tns NA fail_endpoints NA total_endpoints NA]
    if {![file exists $path]} {
        return $result
    }
    set fp [open $path r]
    set lines [split [read $fp] "\n"]
    close $fp
    foreach line $lines {
        if {[regexp {^\s*(-?[0-9]+\.[0-9]+)\s+(-?[0-9]+\.[0-9]+)\s+([0-9]+)\s+([0-9]+)\s+} $line -> wns tns fail total]} {
            dict set result wns $wns
            dict set result tns $tns
            dict set result fail_endpoints $fail
            dict set result total_endpoints $total
            return $result
        }
    }
    return $result
}

proc parse_route_errors {path} {
    if {![file exists $path]} {
        return NA
    }
    set fp [open $path r]
    set text [read $fp]
    close $fp
    if {[regexp {# of nets with routing errors\.+\s*:\s*([0-9]+)} $text -> errors]} {
        return $errors
    }
    return NA
}

proc csv_sanitize {text} {
    regsub -all {[\r\n,]} $text { } text
    return $text
}

proc append_summary {summary_csv summary_txt fields} {
    set fp [open $summary_csv a]
    puts $fp [join [list \
        [dict get $fields name] \
        [dict get $fields place] \
        [dict get $fields phys] \
        [dict get $fields route] \
        [dict get $fields post_phys] \
        [dict get $fields post_route_loops] \
        [dict get $fields status] \
        [dict get $fields wns] \
        [dict get $fields tns] \
        [dict get $fields fail_endpoints] \
        [dict get $fields route_errors] \
        [dict get $fields bitgen_status] \
        [csv_sanitize [dict get $fields error]] \
    ] ","]
    close $fp

    set fp [open $summary_txt a]
    puts $fp "Strategy: [dict get $fields name]"
    puts $fp "  place=[dict get $fields place] phys=[dict get $fields phys] route=[dict get $fields route] post_phys=[dict get $fields post_phys] loops=[dict get $fields post_route_loops]"
    puts $fp "  status=[dict get $fields status] bitgen=[dict get $fields bitgen_status] route_errors=[dict get $fields route_errors]"
    puts $fp "  WNS=[dict get $fields wns] TNS=[dict get $fields tns] failing_endpoints=[dict get $fields fail_endpoints]"
    if {[dict get $fields error] ne ""} {
        puts $fp "  error=[dict get $fields error]"
    }
    puts $fp ""
    close $fp
}

proc run_strategy {base_dcp report_dir summary_csv summary_txt strategy} {
    array set s $strategy
    set name $s(name)
    set out_dir [file join $report_dir $name]
    file mkdir $out_dir

    puts "INFO: === Running strategy $name ==="
    puts "INFO: place=$s(place) phys=$s(phys) route=$s(route) post_phys=$s(post_phys) post_route_loops=$s(post_route_loops)"

    set fields [dict create \
        name $name \
        place $s(place) \
        phys $s(phys) \
        route $s(route) \
        post_phys $s(post_phys) \
        post_route_loops $s(post_route_loops) \
        status STARTED \
        wns NA \
        tns NA \
        fail_endpoints NA \
        route_errors NA \
        bitgen_status NOT_RUN \
        error "" \
    ]

    set timing_rpt [file join $out_dir ${name}_timing_summary_routed.rpt]
    set worst_rpt [file join $out_dir ${name}_worst30_setup.rpt]
    set route_rpt [file join $out_dir ${name}_route_status.rpt]
    set util_rpt [file join $out_dir ${name}_utilization_routed.rpt]
    set clocks_rpt [file join $out_dir ${name}_clocks.rpt]
    set drc_rpt [file join $out_dir ${name}_drc.rpt]
    set bit_file [file join $out_dir ${name}.bit]
    set ltx_file [file join $out_dir ${name}.ltx]
    set routed_dcp [file join $out_dir ${name}_routed.dcp]

    set impl_status [catch {
        open_checkpoint $base_dcp
        opt_design
        run_place_design $s(place)
        run_phys_opt_design $s(phys)
        run_route_design $s(route)

        for {set i 0} {$i < $s(post_route_loops)} {incr i} {
            run_phys_opt_design $s(post_phys)
            route_design -preserve
        }

        report_timing_summary -delay_type max -report_unconstrained -check_timing_verbose -file $timing_rpt
        report_timing -delay_type max -sort_by group -max_paths 30 -nworst 1 -file $worst_rpt
        report_route_status -file $route_rpt
        report_utilization -file $util_rpt
        report_clocks -file $clocks_rpt
        report_drc -file $drc_rpt
        write_checkpoint -force $routed_dcp
        write_debug_probes -force $ltx_file
    } impl_error]

    if {$impl_status == 0} {
        dict set fields status IMPLEMENTED
        set bit_status [catch {write_bitstream -force $bit_file} bit_error]
        if {$bit_status == 0} {
            dict set fields bitgen_status OK
        } else {
            dict set fields bitgen_status FAILED
            dict set fields error $bit_error
        }
    } else {
        dict set fields status FAILED
        dict set fields error $impl_error
    }

    if {[file exists $timing_rpt]} {
        set timing [parse_timing_summary $timing_rpt]
        dict set fields wns [dict get $timing wns]
        dict set fields tns [dict get $timing tns]
        dict set fields fail_endpoints [dict get $timing fail_endpoints]
    }
    dict set fields route_errors [parse_route_errors $route_rpt]

    append_summary $summary_csv $summary_txt $fields
    catch {close_design}
}

puts "INFO: Checking E:/Xilinx/rtl fixed-divider RTL markers"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] "FIXED_SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] ".clock_div(16'h0000)"
assert_file_contains [file join $rtl_dir spi_link_tx_fifo_auto_top.v] "module spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir sync_sdp_byte_ram.v] "module sync_sdp_byte_ram"
assert_file_contains [file join $rtl_dir pynq_spi_link_tx_top.v] "spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "parameter \[15:0\] SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "FIXED_DIV"
assert_file_contains [file join $rtl_dir simple_reg_if.v] "FIXED_SPI_CLOCK_DIV"

set fp [open $summary_csv w]
puts $fp "name,place,phys,route,post_phys,post_route_loops,status,wns,tns,fail_endpoints,route_errors,bitgen_status,error"
close $fp
set fp [open $summary_txt w]
puts $fp "TX fixed-divider 200 MHz implementation sweep"
puts $fp "Report directory: $report_dir"
puts $fp "Project: $project_path"
puts $fp ""
close $fp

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

puts "INFO: Resetting top synth run"
if {[llength [get_runs -quiet synth_1]] != 0} {
    reset_run synth_1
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
set bram_cells [concat [get_cells -quiet -hier -filter {REF_NAME == RAMB18E1}] \
                       [get_cells -quiet -hier -filter {REF_NAME == RAMB36E1}]]
if {[llength $bram_cells] < 2} {
    error "FIFO-only synthesized design requires at least two block RAM cells; found [llength $bram_cells]: $bram_cells"
}
set fifo_stage_ram64 {}
foreach cell [get_cells -quiet -hier] {
    set ref_name [get_property REF_NAME $cell]
    set cell_name [get_property NAME $cell]
    if {[string match "RAM64*" $ref_name] &&
        (([string first "u_fifo_ram" $cell_name] >= 0) ||
         ([string first "u_stage_ram" $cell_name] >= 0))} {
        lappend fifo_stage_ram64 $cell
    }
}
if {[llength $fifo_stage_ram64] != 0} {
    error "FIFO/staging RAM unexpectedly inferred distributed RAM64 cells: $fifo_stage_ram64"
}
puts "INFO: FIFO-only BRAM check passed: [llength $bram_cells] RAMB18E1/RAMB36E1 cells"
write_checkpoint -force $fifo_only_synth_dcp
close_design

set strategies [list \
    [list name extra_post_place_aggr_post place ExtraPostPlacementOpt phys AggressiveExplore route Explore post_phys AggressiveExplore post_route_loops 1] \
]

foreach strategy $strategies {
    run_strategy $fifo_only_synth_dcp $report_dir $summary_csv $summary_txt $strategy
}

puts "INFO: TX fixed-divider implementation sweep complete"
puts "INFO: Summary CSV: $summary_csv"
puts "INFO: Summary TXT: $summary_txt"

close_project
