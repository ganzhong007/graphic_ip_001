puts "LIC=$env(XILINXD_LICENSE_FILE)"
# Quick synth probe on empty design for zu15eg
create_project lic_probe C:/Users/EDY/Documents/openproj001/vg/vg_font/vivado_font_vec/lic_probe -part xczu15eg-ffvb1156-2-i -force
add_files -norecurse C:/Users/EDY/Documents/openproj001/vg/vg_font/hw/ip_repo/font_vec_ip_1.0/hdl/font_vec_ip_p0.v
set_property top font_vec_ip_p0 [current_fileset]
if {[catch {synth_design -top font_vec_ip_p0 -part xczu15eg-ffvb1156-2-i} err]} {
  puts "SYNTH_FAIL: $err"
  exit 1
}
puts "SYNTH_OK"
close_project
exit 0
