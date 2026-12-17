# Creates a Vivado project for the board demo.
#   vivado -mode batch -source scripts/create_project.tcl                        # write-blocking demo (board_top_def)
#   vivado -mode batch -source scripts/create_project.tcl -tclargs board_top     # read-lock demo (Paper 2)
# Add "synth" as a second argument to run synthesis and print utilization.

set root [file normalize [file dirname [info script]]/..]
set top  [expr {$argc > 0 ? [lindex $argv 0] : "board_top_def"}]
set xdc  [expr {$top eq "board_top" ? "board_top_read_lock.xdc" : "board_top_def.xdc"}]
if {$top ni {board_top board_top_def}} { error "top must be board_top or board_top_def" }

create_project $top $root/build/vivado_$top -part xc7s50csga324-1 -force
add_files -norecurse [glob $root/rtl/*.v $root/rtl/*.vh]
set_property file_type {Verilog Header} [get_files aes_pcpi_defs.vh]
add_files -fileset constrs_1 [list $root/constraints/$xdc]  ;# list: the path may contain spaces
add_files -fileset sim_1 [glob $root/sim/tb_*.v]
set_property top $top [current_fileset]
update_compile_order -fileset sources_1

if {[lindex $argv 1] eq "synth"} {
  synth_design -top $top -part xc7s50csga324-1
  report_utilization
}
