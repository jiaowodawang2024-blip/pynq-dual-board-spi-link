set project_path "E:/Xilinx/spi_link_rx_top/spi_link_rx_top/spi_link_rx_top.xpr"

open_project $project_path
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
