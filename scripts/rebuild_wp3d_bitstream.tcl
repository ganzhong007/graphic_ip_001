# Refresh locked wp3d IP then rebuild bitstream
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set WORK [file join $ROOT vivado_font_vec work]
set REPO [file join $ROOT hw ip_repo]
set OUT  [file join $ROOT vivado_font_vec out]
set XPR  [file join $WORK user_led user_led.xpr]

open_project $XPR
set_property ip_repo_paths [list $REPO [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild
open_bd_design [get_files system.bd]

report_ip_status -name ip_status_pre
set ips [get_ips -quiet system_wp3d_render_ip_0_0]
puts "IPS=$ips"
if {[llength $ips]} {
  upgrade_ip $ips
  export_ip_user_files -of_objects $ips -no_script -sync -force -quiet
}
report_ip_status -name ip_status_post

foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *wp3d*}] {
  set_property offset 0x80020000 $s
  set_property range 64K $s
}
validate_bd_design
save_bd_design
generate_target all [get_files system.bd]

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "synth STATUS=[get_property STATUS [get_runs synth_1]] PROGRESS=[get_property PROGRESS [get_runs synth_1]]"
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "impl STATUS=[get_property STATUS [get_runs impl_1]] PROGRESS=[get_property PROGRESS [get_runs impl_1]]"
set bit [file join $WORK user_led user_led.runs impl_1 system_wrapper.bit]
if {![file exists $bit]} {
  puts "ERROR: missing bit"
  exit 1
}
file copy -force $bit [file join $OUT font_vec_system_wrapper.bit]
open_run impl_1
write_hw_platform -fixed -include_bit -force -file [file join $OUT font_vec_system_wrapper.xsa]
puts "DONE bit refreshed with WP3D D0c START NBA fix"
exit
