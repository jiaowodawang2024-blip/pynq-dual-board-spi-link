set script_dir [file dirname [file normalize [info script]]]
source [file join $script_dir create_rx_project.tcl]

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[string first "synth_design Complete" [get_property STATUS [get_runs synth_1]]] < 0} {
    error "RX synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[string first "write_bitstream Complete" [get_property STATUS [get_runs impl_1]]] < 0} {
    error "RX implementation failed"
}

puts "INFO: RX bitstream is under [get_property DIRECTORY [get_runs impl_1]]"
