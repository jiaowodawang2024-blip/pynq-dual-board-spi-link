source [file join [file dirname [file normalize [info script]]] common.tcl]

puts "== open/connect =="
set dev [open_first_xc7z020_device]

puts "setting PROBES.FILE=$tx_ltx_file"
set_property PROBES.FILE $tx_ltx_file $dev
refresh_hw_device $dev

puts "PROBES.FILE=[get_property PROBES.FILE $dev]"
puts "ilas: [get_hw_ilas]"
foreach i [get_hw_ilas] { puts "ILA: $i" }
puts "== done =="
