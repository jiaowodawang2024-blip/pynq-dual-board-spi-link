source [file join [file dirname [file normalize [info script]]] common.tcl]
set ltx_file $rx_ltx_file
set out_file [file join $capture_dir rx_ila_cs_capture.csv]

puts "== open/connect =="
open_hw_manager
connect_hw_server
open_hw_target [lindex [get_hw_targets] 0]
set dev [lindex [get_hw_devices xc7z020*] 0]
current_hw_device $dev
set_property PROBES.FILE $ltx_file $dev
refresh_hw_device $dev

set ila [lindex [get_hw_ilas] 0]
puts "ila=$ila"

set cs_probe [get_hw_probes spi_cs_n_IBUF -of_objects $ila]
puts "trigger probe=$cs_probe"
set_property TRIGGER_COMPARE_VALUE eq1'b0 $cs_probe

puts "== run ILA: trigger on spi_cs_n low =="
run_hw_ila $ila
puts "ILA armed. Start TX now if not already running."
wait_on_hw_ila $ila
puts "ILA triggered/done."

set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file -force $out_file $data
puts "capture_csv=$out_file"
puts "== done =="
