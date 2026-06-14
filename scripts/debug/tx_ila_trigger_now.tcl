source [file join [file dirname [file normalize [info script]]] common.tcl]

set out_file [file join $capture_dir tx_ila_trigger_now.csv]

puts "== open/connect =="
set dev [open_first_xc7z020_device]
set_property PROBES.FILE $tx_ltx_file $dev
refresh_hw_device $dev

set ila [first_hw_ila *u_ila_tx_ack*]
puts "ila=$ila"

puts "run trigger_now"
run_hw_ila -trigger_now $ila
wait_on_hw_ila $ila

set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file -force $out_file $data
puts "capture_csv=$out_file"
puts "== done =="
