set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
source [file join $script_dir create_rx_dual_dma_axu4evp_project.tcl]

proc assert_report_timing_clean {timing_report} {
    if {![file exists $timing_report]} {
        error "Cannot find routed timing summary: $timing_report"
    }
    set fh [open $timing_report r]
    set data [read $fh]
    close $fh
    if {[regexp {Timing constraints are not met} $data]} {
        error "RX dual DMA AXU4EVP routed timing failed: see $timing_report"
    }
}

proc hwh_param_value {data name} {
    if {[regexp [format {<PARAMETER[^>]*NAME="%s"[^>]*VALUE="([^"]+)"} $name] $data -> value]} {
        return $value
    }
    if {[regexp [format {<PARAMETER[^>]*VALUE="([^"]+)"[^>]*NAME="%s"} $name] $data -> value]} {
        return $value
    }
    return ""
}

proc hwh_port_attr {data name attr} {
    if {[regexp [format {<PORT[^>]*NAME="%s"[^>]*%s="([^"]+)"} $name $attr] $data -> value]} {
        return $value
    }
    if {[regexp [format {<PORT[^>]*%s="([^"]+)"[^>]*NAME="%s"} $attr $name] $data -> value]} {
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

proc assert_port_on_pl0 {data port_name expected_hz} {
    set clk_hz [hwh_port_attr $data $port_name CLKFREQUENCY]
    set signame [hwh_port_attr $data $port_name SIGNAME]
    assert_numeric_near "$port_name CLKFREQUENCY" $clk_hz $expected_hz 10000 "Hz"
    if {$signame ne "zynq_ultra_ps_e_0_pl_clk0"} {
        error "$port_name is clocked by $signame, expected zynq_ultra_ps_e_0_pl_clk0"
    }
}

proc assert_axu4evp_hwh_boot_compatible_clock {hwh_file} {
    set fh [open $hwh_file r]
    set data [read $fh]
    close $fh
    if {[hwh_param_value $data PSU__FPGA_PL1_ENABLE] eq "1"} {
        error "$hwh_file reports PSU__FPGA_PL1_ENABLE=1; AXU4EVP BOOT flow must not depend on PL1"
    }
    if {[regexp {<PORT[^>]*NAME="pl_clk1"} $data] ||
        [regexp {SIGNAME="[^"]*pl_clk1} $data] ||
        [regexp {CLK_DOMAIN[^>]*VALUE="[^"]*pl_clk1} $data]} {
        error "$hwh_file still contains a PL1 clock connection; AXU4EVP RX must be PL0-only"
    }
    assert_numeric_near "PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ" \
        [hwh_param_value $data PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ] 200.0 0.001 "MHz"
    foreach port_name [list \
        pl_clk0 \
        maxihpm0_lpd_aclk \
        saxihpc0_fpd_aclk \
        s_axi_lite_aclk \
        m_axi_s2mm_aclk \
        s_axis_aclk \
        m_axis_aclk \
        s_axi_aclk \
        m_axi_aclk \
        S_AXI_ACLK] {
        assert_port_on_pl0 $data $port_name 199998001
    }
    foreach required_name [list axi_dma_0 axis_cc dma_ctrl_cc rxwrap] {
        if {![regexp $required_name $data]} {
            error "$hwh_file does not include $required_name"
        }
    }
}

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[string first "synth_design Complete" [get_property STATUS [get_runs synth_1]]] < 0} {
    error "RX dual DMA AXU4EVP synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[string first "write_bitstream Complete" [get_property STATUS [get_runs impl_1]]] < 0} {
    error "RX dual DMA AXU4EVP implementation/bitgen failed"
}

set impl_dir [get_property DIRECTORY [get_runs impl_1]]
open_run impl_1
set report_dir [file join $repo_root build reports rx_dual_dma_axu4evp]
file mkdir $report_dir
set timing_report [file join $report_dir rx_dual_dma_axu4evp_timing_summary_routed.rpt]
set timing_paths_report [file join $report_dir rx_dual_dma_axu4evp_worst_setup_paths.rpt]
set route_report [file join $report_dir rx_dual_dma_axu4evp_route_status.rpt]
set drc_report [file join $report_dir rx_dual_dma_axu4evp_drc.rpt]
set util_report [file join $report_dir rx_dual_dma_axu4evp_utilization.rpt]

report_timing_summary -delay_type max -report_unconstrained -check_timing_verbose -file $timing_report
report_timing -delay_type max -max_paths 5 -sort_by group -file $timing_paths_report
report_route_status -file $route_report
report_drc -file $drc_report
report_utilization -hierarchical -file $util_report
assert_report_timing_clean $timing_report
set drc_errors [get_drc_violations -quiet -filter {SEVERITY == "Error"}]
if {[llength $drc_errors] != 0} {
    error "RX dual DMA AXU4EVP DRC has [llength $drc_errors] error(s): see $drc_report"
}

set artifact_dir [file join $repo_root artifacts rx axu4evp]
file mkdir $artifact_dir
set bit_candidates [glob -nocomplain [file join $impl_dir rx_dma_bd_wrapper.bit]]
if {[llength $bit_candidates] == 0} {
    error "Cannot find generated bitstream under $impl_dir"
}
set bit_src [lindex $bit_candidates 0]
set hwh_candidates [glob -nocomplain \
    [file join $project_dir $project_name.srcs sources_1 bd rx_dma_bd hw_handoff *.hwh] \
    [file join $project_dir $project_name.gen sources_1 bd rx_dma_bd hw_handoff *.hwh]]
if {[llength $hwh_candidates] == 0} {
    error "Cannot find generated RX dual DMA AXU4EVP HWH under $project_dir"
}
set hwh_src [lindex $hwh_candidates 0]
assert_axu4evp_hwh_boot_compatible_clock $hwh_src

file copy -force $bit_src [file join $artifact_dir spi_link_rx_dual_dma_axu4evp.bit]
file copy -force $hwh_src [file join $artifact_dir spi_link_rx_dual_dma_axu4evp.hwh]
puts "INFO: AXU4EVP RX dual DMA bitstream copied to [file join $artifact_dir spi_link_rx_dual_dma_axu4evp.bit]"
puts "INFO: AXU4EVP RX dual DMA metadata copied to [file join $artifact_dir spi_link_rx_dual_dma_axu4evp.hwh]"
puts "INFO: Reports written under $report_dir"
