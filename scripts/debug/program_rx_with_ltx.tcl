source [file join [file dirname [file normalize [info script]]] common.tcl]
set bit_file $rx_bit_file
set ltx_file $rx_ltx_file

puts "== open/connect =="
open_hw_manager
connect_hw_server
set targets [get_hw_targets]
puts "targets: $targets"
if {[llength $targets] == 0} {
    error "No hardware targets found"
}

set target [lindex $targets 0]
puts "opening target: $target"
open_hw_target $target

set devs [get_hw_devices xc7z020*]
puts "xc7z020 devices: $devs"
if {[llength $devs] == 0} {
    error "No xc7z020 device found on target"
}

set dev [lindex $devs 0]
current_hw_device $dev
puts "current device: $dev"

puts "setting PROGRAM.FILE=$bit_file"
set_property PROGRAM.FILE $bit_file $dev
puts "setting PROBES.FILE=$ltx_file"
set_property PROBES.FILE $ltx_file $dev

puts "== program =="
program_hw_devices $dev
refresh_hw_device $dev

puts "PROGRAM.FILE=[get_property PROGRAM.FILE $dev]"
puts "PROBES.FILE=[get_property PROBES.FILE $dev]"
puts "vios: [get_hw_vios]"
puts "ilas: [get_hw_ilas]"
foreach v [get_hw_vios] { puts "VIO: $v" }
foreach i [get_hw_ilas] { puts "ILA: $i" }
puts "== done =="
