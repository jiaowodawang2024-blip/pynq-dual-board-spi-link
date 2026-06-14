source [file join [file dirname [file normalize [info script]]] common.tcl]

set out_file [file join $capture_dir tx_ila_ack_capture.csv]
set trigger_name "ack_sample_en"
if {[info exists ::env(TX_ILA_TRIGGER)]} {
    set trigger_name $::env(TX_ILA_TRIGGER)
}

puts "== open/connect =="
set dev [open_first_xc7z020_device]
set_property PROBES.FILE $tx_ltx_file $dev
refresh_hw_device $dev

set ila [first_hw_ila *u_ila_tx_ack*]
puts "ila=$ila"

if {$trigger_name eq "ack_hit"} {
    set trig_probe [first_probe $ila [list *ack_seq_ack_w* probe13]]
} elseif {$trigger_name eq "nack_hit"} {
    set trig_probe [first_probe $ila [list *ack_seq_nack_w* probe14]]
} elseif {$trigger_name eq "rx_valid"} {
    set trig_probe [first_probe $ila [list *phy_rx_valid_w* probe15]]
} else {
    set trig_probe [first_probe $ila [list *ack_sample_en_w* probe8]]
}
set_property TRIGGER_COMPARE_VALUE eq1'b1 $trig_probe

puts "== run TX ILA: trigger=$trigger_name high =="
run_hw_ila $ila
puts "TX ILA armed. Start the PYNQ Python test now."
wait_on_hw_ila $ila
puts "TX ILA triggered/done."

set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file -force $out_file $data
puts "capture_csv=$out_file"
puts "== done =="
