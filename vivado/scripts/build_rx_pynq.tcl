set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
source [file join $script_dir create_rx_pynq_project.tcl]

proc assert_rx_hwh_100mhz {hwh_file} {
    set fh [open $hwh_file r]
    set data [read $fh]
    close $fh
    if {![regexp {PCW_FPGA0_PERIPHERAL_FREQMHZ" VALUE="100(\.0+)?"} $data]} {
        error "$hwh_file does not report PCW_FPGA0_PERIPHERAL_FREQMHZ=100.0"
    }
    if {![regexp {<PORT CLKFREQUENCY="100000000"[^>]*NAME="S_AXI_ACLK"} $data]} {
        error "$hwh_file does not report S_AXI_ACLK CLKFREQUENCY=100000000"
    }
}

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[string first "synth_design Complete" [get_property STATUS [get_runs synth_1]]] < 0} {
    error "RX PYNQ synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[string first "write_bitstream Complete" [get_property STATUS [get_runs impl_1]]] < 0} {
    error "RX PYNQ implementation failed"
}

set artifact_dir [file join $repo_root artifacts rx]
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
set bit_src [file join $impl_dir rx_pynq_bd_wrapper.bit]
set hwh_candidates [glob -nocomplain \
    [file join $repo_root build/vivado/rx_pynq spi_link_rx_pynq.srcs sources_1 bd rx_pynq_bd hw_handoff *.hwh] \
    [file join $repo_root build/vivado/rx_pynq spi_link_rx_pynq.gen sources_1 bd rx_pynq_bd hw_handoff *.hwh]]

if {![file exists $bit_src]} {
    error "Cannot find generated bitstream: $bit_src"
}
if {[llength $hwh_candidates] == 0} {
    error "Cannot find generated RX PYNQ HWH under build/vivado/rx_pynq"
}

set hwh_src [lindex $hwh_candidates 0]
assert_rx_hwh_100mhz $hwh_src

foreach output_dir $output_dirs {
    file copy -force $bit_src [file join $output_dir spi_link_rx_pynq.bit]
    file copy -force $hwh_src [file join $output_dir spi_link_rx_pynq.hwh]
    puts "INFO: RX PYNQ bitstream copied to [file join $output_dir spi_link_rx_pynq.bit]"
    puts "INFO: RX PYNQ metadata copied to [file join $output_dir spi_link_rx_pynq.hwh]"
}
