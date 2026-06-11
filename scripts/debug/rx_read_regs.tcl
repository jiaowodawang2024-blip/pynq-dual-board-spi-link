source [file join [file dirname [file normalize [info script]]] common.tcl]
set ltx_file $rx_ltx_file

proc vio_probe {vio name} {
    return [get_hw_probes $name -of_objects $vio]
}

proc vio_set {vio name value} {
    set p [vio_probe $vio $name]
    set_property OUTPUT_VALUE $value $p
    commit_hw_vio $p
}

proc vio_refresh {vio} {
    refresh_hw_vio $vio
}

proc vio_input {vio name} {
    vio_refresh $vio
    set p [vio_probe $vio $name]
    return [get_property INPUT_VALUE $p]
}

proc rx_read {vio addr} {
    vio_set $vio reg_rd_addr [format "%02x" $addr]
    vio_set $vio reg_rd_en 1
    after 20
    vio_set $vio reg_rd_en 0
    after 20
    return [vio_input $vio reg_rd_data]
}

puts "== open/connect =="
open_hw_manager
connect_hw_server
open_hw_target [lindex [get_hw_targets] 0]
set dev [lindex [get_hw_devices xc7z020*] 0]
current_hw_device $dev
set_property PROBES.FILE $ltx_file $dev
refresh_hw_device $dev

set vio [lindex [get_hw_vios] 0]
puts "vio=$vio"
puts "initial reg_rd_data=[vio_input $vio reg_rd_data]"

puts "== RX register read =="
foreach pair {
    {0x04 STATUS}
    {0x20 RX_PACKET_CNT}
    {0x24 ACK_CNT}
    {0x28 NACK_CNT}
    {0x2C CRC_ERROR_CNT}
    {0x30 HEADER_ERROR_CNT}
    {0x34 SEQ_ERROR_CNT}
    {0x38 PAYLOAD_ERROR_CNT}
    {0x3C BYTE_ERROR_CNT}
    {0x40 BIT_ERROR_CNT}
    {0x44 LAST_PACKET_ID}
    {0x48 LAST_ERROR_PACKET_ID}
    {0x4C LAST_ERROR_TYPE}
} {
    set addr [expr [lindex $pair 0]]
    set name [lindex $pair 1]
    set val [rx_read $vio $addr]
    puts [format "%-22s @0x%02X = 0x%s" $name $addr $val]
}

puts "== done =="
