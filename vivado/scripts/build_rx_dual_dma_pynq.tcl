set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
source [file join $script_dir create_rx_dual_dma_pynq_project.tcl]

proc hwh_param_value {data name} {
    if {[regexp [format {<PARAMETER[^>]*NAME="%s"[^>]*VALUE="([^"]+)"} $name] $data -> value]} {
        return $value
    }
    if {[regexp [format {<PARAMETER[^>]*VALUE="([^"]+)"[^>]*NAME="%s"} $name] $data -> value]} {
        return $value
    }
    return ""
}

proc hwh_port_clk_hz {data name} {
    if {[regexp [format {<PORT[^>]*NAME="%s"[^>]*CLKFREQUENCY="([^"]+)"} $name] $data -> value]} {
        return $value
    }
    if {[regexp [format {<PORT[^>]*CLKFREQUENCY="([^"]+)"[^>]*NAME="%s"} $name] $data -> value]} {
        return $value
    }
    return ""
}

proc assert_numeric_near {label actual expected tolerance unit} {
    if {$actual eq ""} {
        error "$label is missing from HWH"
    }
    if {[catch {expr {abs(double($actual) - double($expected))}} delta]} {
        error "$label is not numeric in HWH: $actual"
    }
    if {$delta > $tolerance} {
        error "$label is $actual $unit, expected near $expected $unit (+/- $tolerance)"
    }
}

proc assert_dual_rx_hwh_mixed_clocks {hwh_file} {
    set fh [open $hwh_file r]
    set data [read $fh]
    close $fh
    assert_numeric_near "PCW_FPGA0_PERIPHERAL_FREQMHZ" \
        [hwh_param_value $data PCW_FPGA0_PERIPHERAL_FREQMHZ] 200.0 0.001 "MHz"
    # Vivado/PS integer dividers can report an actual clock slightly below the requested 142.857132 MHz.
    assert_numeric_near "PCW_FPGA1_PERIPHERAL_FREQMHZ" \
        [hwh_param_value $data PCW_FPGA1_PERIPHERAL_FREQMHZ] 142.857132 0.01 "MHz"
    assert_numeric_near "PCW_ACT_FPGA1_PERIPHERAL_FREQMHZ" \
        [hwh_param_value $data PCW_ACT_FPGA1_PERIPHERAL_FREQMHZ] 142.857132 0.01 "MHz"
    assert_numeric_near "FCLK_CLK1 CLKFREQUENCY" \
        [hwh_port_clk_hz $data FCLK_CLK1] 142857132 10000 "Hz"
    assert_numeric_near "S_AXI_HP0_ACLK CLKFREQUENCY" \
        [hwh_port_clk_hz $data S_AXI_HP0_ACLK] 142857132 10000 "Hz"
    assert_numeric_near "S_AXI_ACLK CLKFREQUENCY" \
        [hwh_port_clk_hz $data S_AXI_ACLK] 200000000 1000 "Hz"
    if {![regexp {axi_dma_0} $data]} {
        error "$hwh_file does not include axi_dma_0"
    }
    if {![regexp {axis_cc} $data]} {
        error "$hwh_file does not include axis_cc"
    }
}

proc assert_routed_timing_clean {timing_report} {
    if {![file exists $timing_report]} {
        error "Cannot find routed timing summary: $timing_report"
    }

    set fh [open $timing_report r]
    set data [read $fh]
    close $fh

    if {[regexp {Timing constraints are not met} $data]} {
        error "RX dual DMA routed timing failed: see $timing_report"
    }
}

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[string first "synth_design Complete" [get_property STATUS [get_runs synth_1]]] < 0} {
    error "RX dual DMA PYNQ synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[string first "write_bitstream Complete" [get_property STATUS [get_runs impl_1]]] < 0} {
    error "RX dual DMA PYNQ implementation failed"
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
set bit_src [file join $impl_dir rx_dma_bd_wrapper.bit]
set timing_report [file join $impl_dir rx_dma_bd_wrapper_timing_summary_routed.rpt]
set hwh_candidates [glob -nocomplain \
    [file join $project_dir rxddma.srcs sources_1 bd rx_dma_bd hw_handoff *.hwh] \
    [file join $project_dir rxddma.gen sources_1 bd rx_dma_bd hw_handoff *.hwh]]

if {![file exists $bit_src]} {
    error "Cannot find generated bitstream: $bit_src"
}
if {[llength $hwh_candidates] == 0} {
    error "Cannot find generated RX dual DMA PYNQ HWH under $project_dir"
}

set hwh_src [lindex $hwh_candidates 0]
assert_routed_timing_clean $timing_report
assert_dual_rx_hwh_mixed_clocks $hwh_src

foreach output_dir $output_dirs {
    file copy -force $bit_src [file join $output_dir spi_link_rx_dual_dma_pynq.bit]
    file copy -force $hwh_src [file join $output_dir spi_link_rx_dual_dma_pynq.hwh]
    puts "INFO: RX dual DMA PYNQ bitstream copied to [file join $output_dir spi_link_rx_dual_dma_pynq.bit]"
    puts "INFO: RX dual DMA PYNQ metadata copied to [file join $output_dir spi_link_rx_dual_dma_pynq.hwh]"
}
