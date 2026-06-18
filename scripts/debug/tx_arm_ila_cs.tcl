source [file join [file dirname [file normalize [info script]]] common.tcl]

set trigger_position 4096
if {[info exists ::env(ILA_TRIGGER_POSITION)]} {
    set trigger_position $::env(ILA_TRIGGER_POSITION)
}

set out_base [file join $capture_dir tx_ila_cs_capture]
if {[info exists ::env(TX_ILA_OUT_BASENAME)]} {
    set out_base [file join $capture_dir $::env(TX_ILA_OUT_BASENAME)]
}
set out_csv "${out_base}.csv"
set out_ila "${out_base}.ila"

puts "== TX ILA CS arm configuration =="
puts "tx_ltx_file=$tx_ltx_file"
puts "capture_dir=$capture_dir"
puts "trigger_position=$trigger_position"
puts "out_csv=$out_csv"
puts "out_ila=$out_ila"

puts "== open/connect =="
set dev [open_first_xc7z020_device]

if {[info exists ::env(TX_ILA_PROGRAM)] && $::env(TX_ILA_PROGRAM)} {
    puts "programming TX device before arming"
    puts "tx_bit_file=$tx_bit_file"
    set_property PROGRAM.FILE $tx_bit_file $dev
    set_property PROBES.FILE $tx_ltx_file $dev
    program_hw_devices $dev
}

set_property PROBES.FILE $tx_ltx_file $dev
refresh_hw_device $dev

set ila [first_hw_ila *u_ila_tx_ack*]
puts "ila=$ila"

puts "available probes:"
foreach probe [lsort [get_hw_probes -quiet -of_objects $ila]] {
    puts "  $probe"
}

set cs_probe [first_probe $ila [list \
    *spi_cs_n \
    *spi_cs_n* \
    probe0 \
]]
puts "trigger_probe=$cs_probe"
puts "trigger_value=eq1'b0"
set_property TRIGGER_COMPARE_VALUE eq1'b0 $cs_probe
catch {set_property CONTROL.TRIGGER_POSITION $trigger_position $ila}

puts "== run TX ILA: trigger on spi_cs_n low =="
run_hw_ila $ila
puts "TX ILA armed. Start the PYNQ TX/RX test now."
wait_on_hw_ila $ila
puts "TX ILA triggered/done."

set data [upload_hw_ila_data $ila]
write_hw_ila_data -force $out_ila $data
write_hw_ila_data -csv_file -force $out_csv $data
puts "capture_ila=$out_ila"
puts "capture_csv=$out_csv"
puts "== done =="
