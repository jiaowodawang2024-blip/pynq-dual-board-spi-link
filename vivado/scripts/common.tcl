set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]

set default_rx_bit_file [file join $repo_root pynq/spi_link_rx_pynq.bit]
set default_rx_ltx_file [file join $repo_root pynq/spi_link_rx_pynq.ltx]
if {![file exists $default_rx_bit_file]} {
    set default_rx_bit_file [file join $repo_root build/vivado/rx_pynq/spi_link_rx_pynq.runs/impl_1/rx_pynq_bd_wrapper.bit]
}
if {![file exists $default_rx_ltx_file]} {
    set default_rx_ltx_file [file join $repo_root build/vivado/rx_pynq/spi_link_rx_pynq.runs/impl_1/rx_pynq_bd_wrapper.ltx]
}

if {[info exists ::env(RX_BIT_FILE)]} {
    set rx_bit_file [file normalize $::env(RX_BIT_FILE)]
} else {
    set rx_bit_file $default_rx_bit_file
}

if {[info exists ::env(RX_LTX_FILE)]} {
    set rx_ltx_file [file normalize $::env(RX_LTX_FILE)]
} else {
    set rx_ltx_file $default_rx_ltx_file
}

if {[info exists ::env(CAPTURE_DIR)]} {
    set capture_dir [file normalize $::env(CAPTURE_DIR)]
} else {
    set capture_dir [file join $repo_root build/captures]
}
file mkdir $capture_dir

proc open_first_xc7z020_device {} {
    open_hw_manager
    connect_hw_server
    set targets [get_hw_targets]
    puts "targets: $targets"
    if {[llength $targets] == 0} {
        error "No hardware targets found"
    }
    open_hw_target [lindex $targets 0]

    set devs [get_hw_devices xc7z020*]
    puts "xc7z020 devices: $devs"
    if {[llength $devs] == 0} {
        error "No xc7z020 device found on target"
    }

    set dev [lindex $devs 0]
    current_hw_device $dev
    puts "current device: $dev"
    return $dev
}

proc first_hw_ila {{name_glob *}} {
    set ilas [get_hw_ilas -quiet $name_glob]
    if {[llength $ilas] == 0} {
        set ilas [get_hw_ilas -quiet]
    }
    puts "ilas: $ilas"
    if {[llength $ilas] == 0} {
        error "No ILA core found. Check that the .ltx matches the programmed bitstream."
    }
    return [lindex $ilas 0]
}

proc first_probe {ila patterns} {
    foreach pattern $patterns {
        set probes [get_hw_probes -quiet $pattern -of_objects $ila]
        if {[llength $probes] != 0} {
            puts "probe($pattern)=[lindex $probes 0]"
            return [lindex $probes 0]
        }
    }
    error "None of these probes were found on $ila: $patterns"
}
