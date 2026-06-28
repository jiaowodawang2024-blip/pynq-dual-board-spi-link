set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
source [file join $script_dir create_tx_project.tcl]

proc assert_tx_hwh_core_clock {hwh_file} {
    set fh [open $hwh_file r]
    set data [read $fh]
    close $fh
    if {![regexp {<PARAMETER[^>]*NAME="PCW_FPGA0_PERIPHERAL_FREQMHZ"[^>]*VALUE="200(\.0+)?"} $data]} {
        error "$hwh_file does not report PCW_FPGA0_PERIPHERAL_FREQMHZ=200.0"
    }
    if {![regexp {<PORT[^>]*NAME="S_AXI_ACLK"[^>]*CLKFREQUENCY="200000000"} $data] &&
        ![regexp {<PORT[^>]*CLKFREQUENCY="200000000"[^>]*NAME="S_AXI_ACLK"} $data]} {
        error "$hwh_file does not report TX S_AXI_ACLK CLKFREQUENCY=200000000"
    }
}

proc assert_impl_timing_clean {report_file} {
    open_run impl_1
    report_timing_summary -delay_type max -report_unconstrained -check_timing_verbose -file $report_file
    set setup_paths [get_timing_paths -max_paths 1 -setup]
    if {[llength $setup_paths] != 0} {
        set setup_slack [get_property SLACK [lindex $setup_paths 0]]
        puts "INFO: worst setup slack = $setup_slack ns"
        if {[expr {double($setup_slack) < 0.0}]} {
            error "TX implementation setup timing failed: WNS=$setup_slack ns"
        }
    }
    set hold_paths [get_timing_paths -max_paths 1 -hold]
    if {[llength $hold_paths] != 0} {
        set hold_slack [get_property SLACK [lindex $hold_paths 0]]
        puts "INFO: worst hold slack = $hold_slack ns"
        if {[expr {double($hold_slack) < 0.0}]} {
            error "TX implementation hold timing failed: WHS=$hold_slack ns"
        }
    }
}

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[string first "synth_design Complete" [get_property STATUS [get_runs synth_1]]] < 0} {
    error "TX synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[string first "write_bitstream Complete" [get_property STATUS [get_runs impl_1]]] < 0} {
    error "TX implementation failed"
}

set artifact_dir [file join $repo_root artifacts tx]
file mkdir $artifact_dir
set output_dirs [list $artifact_dir [file join $repo_root pynq]]
set sibling_pynq_dir [file normalize [file join $repo_root .. pynq]]
if {[file exists $sibling_pynq_dir]} {
    lappend output_dirs $sibling_pynq_dir
}
foreach output_dir $output_dirs {
    file mkdir $output_dir
}

set impl_dir [get_property DIRECTORY [get_runs impl_1]]
set bit_src [file join $impl_dir tx_pynq_bd_wrapper.bit]
set timing_rpt [file join $impl_dir tx_pynq_bd_wrapper_timing_summary_routed.rpt]
set hwh_candidates [glob -nocomplain \
    [file join $repo_root build/vivado/tx spi_link_tx_top.srcs sources_1 bd bd hw_handoff *.hwh] \
    [file join $repo_root build/vivado/tx spi_link_tx_top.gen sources_1 bd bd hw_handoff *.hwh] \
    [file join $repo_root build/vivado/tx spi_link_tx_top.srcs sources_1 bd tx_pynq_bd hw_handoff *.hwh] \
    [file join $repo_root build/vivado/tx spi_link_tx_top.gen sources_1 bd tx_pynq_bd hw_handoff *.hwh]]

if {![file exists $bit_src]} {
    error "Cannot find generated TX bitstream: $bit_src"
}
if {[llength $hwh_candidates] == 0} {
    error "Cannot find generated TX HWH under build/vivado/tx"
}
set hwh_src [lindex $hwh_candidates 0]
assert_impl_timing_clean $timing_rpt
assert_tx_hwh_core_clock $hwh_src

foreach output_dir $output_dirs {
    file copy -force $bit_src [file join $output_dir spi_link_tx_pynq.bit]
    file copy -force $hwh_src [file join $output_dir spi_link_tx_pynq.hwh]
    puts "INFO: TX PYNQ bitstream copied to [file join $output_dir spi_link_tx_pynq.bit]"
    puts "INFO: TX PYNQ metadata copied to [file join $output_dir spi_link_tx_pynq.hwh]"
}
