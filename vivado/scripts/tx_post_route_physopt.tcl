set impl_dir "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.runs/impl_1"
set routed_dcp "${impl_dir}/tx_pynq_bd_wrapper_routed.dcp"
set opt_dcp "${impl_dir}/tx_pynq_bd_wrapper_routed_postphys.dcp"
set bit_file "${impl_dir}/tx_pynq_bd_wrapper.bit"
set ltx_file "${impl_dir}/tx_pynq_bd_wrapper.ltx"

if {![file exists $routed_dcp]} {
    error "Missing routed checkpoint $routed_dcp"
}

open_checkpoint $routed_dcp
puts "INFO: Running post-route aggressive physical optimization"
phys_opt_design -directive AggressiveExplore
route_design -preserve
phys_opt_design -directive AggressiveExplore
route_design -preserve

report_drc -file "${impl_dir}/tx_pynq_bd_wrapper_drc_routed_postphys.rpt"
report_utilization -file "${impl_dir}/tx_pynq_bd_wrapper_utilization_routed_postphys.rpt"
report_timing_summary -file "${impl_dir}/tx_pynq_bd_wrapper_timing_summary_routed_postphys.rpt"

set worst_path [get_timing_paths -setup -max_paths 1]
if {[llength $worst_path] != 0} {
    puts "INFO: post-route WNS=[get_property SLACK $worst_path]"
}

write_checkpoint -force $opt_dcp
write_debug_probes -force $ltx_file
write_bitstream -force $bit_file
close_design
