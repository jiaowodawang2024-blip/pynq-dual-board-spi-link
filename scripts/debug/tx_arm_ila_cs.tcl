source [file join [file dirname [file normalize [info script]]] common.tcl]

set out_file [file join $capture_dir tx_ila_cs_capture.csv]

puts "== open/connect =="
set dev [open_first_xc7z020_device]
set_property PROBES.FILE $tx_ltx_file $dev
refresh_hw_device $dev

set ila [first_hw_ila *u_ila_tx_ack*]
puts "ila=$ila"

set cs_probe [first_probe $ila [list \
    *spi_cs_n \
    *spi_cs_n* \
    probe0 \
]]
set_property TRIGGER_COMPARE_VALUE eq1'b0 $cs_probe

puts "== run TX ILA: trigger on spi_cs_n low =="
run_hw_ila $ila
puts "TX ILA armed. Start the PYNQ Python test now."
wait_on_hw_ila $ila
puts "TX ILA triggered/done."

set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file -force $out_file $data
puts "capture_csv=$out_file"
puts "== done =="
