# Batch build without touching the Vivado project: synthesis, implementation, reports.
#   vivado -mode batch -source scripts/build.tcl -tclargs [top]
# board_top is implemented with the DDR3 controller and the board constraints.
# Any other top is built out of context against a 125 MHz clock on port `clock`.

set part xc7k160tfbg676-3
set top [expr {$argc > 0 ? [lindex $argv 0] : "board_top"}]
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $root build $top]
file mkdir $out
# Vivado drops stray files in the working directory
cd $out

create_project -in_memory -part $part

if {$top eq "board_top"} {
    # work on a copy: generating the IP writes next to the .xci
    set ip_src [file join $root zenith-hardware.srcs sources_1 ip mig_7series_0]
    set ip_dir [file join $out ip mig_7series_0]
    file delete -force $ip_dir
    file mkdir $ip_dir
    foreach f [glob -directory $ip_src *.xci *.prj] { file copy $f $ip_dir }
    read_ip [file join $ip_dir mig_7series_0.xci]
    generate_target all [get_ips mig_7series_0]
    synth_ip [get_ips mig_7series_0]
}

# packages first
set sources {}
foreach pattern {generated/*_pkg.sv design/*_pkg.sv design/instructions.sv design/*.sv generated/*.sv} {
    foreach f [lsort [glob -nocomplain -directory $root $pattern]] {
        if {$f ni $sources} { lappend sources $f }
    }
}
read_verilog -sv $sources

if {$top eq "board_top"} {
    read_xdc [file join $root constraints board.xdc]
    read_mem [file join $root build loader.hex]     ;# the boot ROM
    synth_design -top $top -part $part
} else {
    synth_design -top $top -part $part -mode out_of_context
    create_clock -name clock -period 8.000 [get_ports clock]
}

opt_design
place_design
phys_opt_design
route_design

report_utilization -file [file join $out utilization.rpt]
report_timing_summary -file [file join $out timing.rpt]
report_drc -file [file join $out drc.rpt]
check_timing -verbose -file [file join $out check_timing.rpt]

set failed 0
foreach {name type} {setup max hold min} {
    set path [get_timing_paths -max_paths 1 -delay_type $type]
    if {[llength $path] == 0} {
        puts "BUILD FAILED: no constrained $name paths"
        set failed 1
        continue
    }
    set slack [get_property SLACK $path]
    puts "BUILD: worst $name slack $slack ns"
    if {$slack < 0} { set failed 1 }
}
if {$failed} {
    puts "BUILD FAILED: timing not met, see $out/timing.rpt"
    exit 1
}
if {$top eq "board_top"} {
    write_bitstream -force [file join $out $top.bit]
}
close [open [file join $out ok] w]
puts "BUILD OK: reports in $out"
