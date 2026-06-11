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

proc rx_write {vio addr data} {
    vio_set $vio reg_wr_addr [format "%02x" $addr]
    vio_set $vio reg_wr_data [format "%08x" $data]
    vio_set $vio reg_wr_en 1
    after 20
    vio_set $vio reg_wr_en 0
    after 20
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

puts "== RX sw_reset pulse =="
rx_write $vio 0x00 0x00000002
after 100

puts "== RX clear_stats pulse =="
rx_write $vio 0x00 0x00000001
after 100

puts "STATUS=[rx_read $vio 0x04]"
puts "RX_PACKET_CNT=[rx_read $vio 0x20]"
puts "ACK_CNT=[rx_read $vio 0x24]"
puts "NACK_CNT=[rx_read $vio 0x28]"
puts "CRC_ERROR_CNT=[rx_read $vio 0x2C]"
puts "HEADER_ERROR_CNT=[rx_read $vio 0x30]"
puts "SEQ_ERROR_CNT=[rx_read $vio 0x34]"
puts "PAYLOAD_ERROR_CNT=[rx_read $vio 0x38]"
puts "BYTE_ERROR_CNT=[rx_read $vio 0x3C]"
puts "BIT_ERROR_CNT=[rx_read $vio 0x40]"
puts "LAST_PACKET_ID=[rx_read $vio 0x44]"
puts "LAST_ERROR_PACKET_ID=[rx_read $vio 0x48]"
puts "LAST_ERROR_TYPE=[rx_read $vio 0x4C]"
puts "== done =="
