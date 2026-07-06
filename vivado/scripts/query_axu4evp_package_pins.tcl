set part_name xczu4ev-sfvc784-1-i
create_project -in_memory -part $part_name
link_design -part $part_name

set pins [get_package_pins -quiet]
puts "INFO: part=$part_name package_pin_count=[llength $pins]"
if {[llength $pins] == 0} {
    error "No package pins returned for $part_name"
}

proc find_package_pin_by_bank_lane {bank lane polarity} {
    set suffix "${bank}"
    set pattern "IO_L${lane}${polarity}_.*_${suffix}"
    set matches [list]
    foreach pin [get_package_pins -quiet] {
        set pin_bank [get_property BANK $pin]
        set pin_func [get_property PIN_FUNC $pin]
        if {$pin_bank eq $bank && [regexp $pattern $pin_func]} {
            lappend matches [list $pin $pin_func]
        }
    }
    if {[llength $matches] != 1} {
        error "Expected one PACKAGE_PIN for bank=$bank lane=$lane polarity=$polarity, got [llength $matches]: $matches"
    }
    return [lindex $matches 0]
}

set targets [list \
    [list AXU4EVP_FMC_LA20_P_PACKAGE_PIN FMC_LA20_P B66_L2_P 66 2 P] \
    [list AXU4EVP_FMC_LA19_P_PACKAGE_PIN FMC_LA19_P B66_L3_P 66 3 P] \
    [list AXU4EVP_FMC_LA32_P_PACKAGE_PIN FMC_LA32_P B65_L24_P 65 24 P] \
    [list AXU4EVP_FMC_LA33_P_PACKAGE_PIN FMC_LA33_P B66_L8_P 66 8 P] \
    [list AXU4EVP_FMC_LA01_P_PACKAGE_PIN FMC_LA01_P B65_L13_P 65 13 P] \
    [list AXU4EVP_FMC_LA06_P_PACKAGE_PIN FMC_LA06_P B65_L22_P 65 22 P] \
    [list AXU4EVP_FMC_LA05_P_PACKAGE_PIN FMC_LA05_P B65_L20_P 65 20 P] \
    [list AXU4EVP_FMC_LA10_P_PACKAGE_PIN FMC_LA10_P B65_L6_P 65 6 P] \
]

foreach target $targets {
    lassign $target var_name fmc_name board_name bank lane polarity
    set result [find_package_pin_by_bank_lane $bank $lane $polarity]
    set pin [lindex $result 0]
    set pin_func [lindex $result 1]
    puts [format "%-38s %-11s %-10s PACKAGE_PIN=%-4s PIN_FUNC=%s" \
        $var_name $fmc_name $board_name $pin $pin_func]
}
