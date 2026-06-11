source [file join [file dirname [file normalize [info script]]] common.tcl]
set ltx_file $rx_ltx_file
set out_file [file join $capture_dir rx_ila_trigger_now.csv]

open_hw_manager
connect_hw_server
open_hw_target [lindex [get_hw_targets] 0]
set dev [lindex [get_hw_devices xc7z020*] 0]
current_hw_device $dev
set_property PROBES.FILE $ltx_file $dev
refresh_hw_device $dev
set ila [lindex [get_hw_ilas] 0]
puts "ila=$ila"

puts "props before:"
foreach prop {CONTROL.DATA_DEPTH CONTROL.TRIGGER_POSITION CORE_STATUS} {
    catch {puts "$prop=[get_property $prop $ila]"}
}

puts "run trigger_now"
run_hw_ila -trigger_now $ila
wait_on_hw_ila $ila

puts "props after:"
foreach prop {CORE_STATUS STATUS SAMPLE_COUNT TRIGGER_POSITION} {
    catch {puts "$prop=[get_property $prop $ila]"}
}

set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file -force $out_file $data
puts "capture_csv=$out_file"
puts "== done =="
