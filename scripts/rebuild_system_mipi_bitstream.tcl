set ROOT [file normalize [file join [file dirname [info script]] ..]]
set WORK [file join $ROOT vivado_font_vec work]
set OUT  [file join $ROOT vivado_font_vec out]
set XPR  [file join $WORK user_led user_led.xpr]

if {![file exists $XPR]} {
  puts "ERROR: missing $XPR"
  exit 1
}

file mkdir $OUT
open_project $XPR
set_property ip_repo_paths [list [file join $ROOT hw ip_repo] [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild
set wp3d_ips [get_ips -quiet *wp3d*]
if {[llength $wp3d_ips]} {
  upgrade_ip $wp3d_ips
}

open_bd_design [get_files system.bd]
validate_bd_design
save_bd_design
generate_target all [get_files system.bd]
make_wrapper -files [get_files system.bd] -top -import
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "synth STATUS=[get_property STATUS [get_runs synth_1]] PROGRESS=[get_property PROGRESS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  puts "ERROR: synth failed"
  exit 1
}

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "impl STATUS=[get_property STATUS [get_runs impl_1]] PROGRESS=[get_property PROGRESS [get_runs impl_1]]"
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
  puts "ERROR: impl failed"
  exit 1
}

set bit [file join $WORK user_led user_led.runs impl_1 system_wrapper.bit]
if {![file exists $bit]} {
  puts "ERROR: missing $bit"
  exit 1
}
file copy -force $bit [file join $OUT system_mipi_m2.bit]
puts "DONE bit=$bit -> out/system_mipi_m2.bit"
exit
