# M1b: add ATK MIPI DSI colorbar RTL alongside font_vec/WP3D BD; rebuild bit/XSA
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set WORK [file join $ROOT vivado_font_vec work]
set REPO [file join $ROOT hw ip_repo]
set OUT  [file join $ROOT vivado_font_vec out]
set XPR  [file join $WORK user_led user_led.xpr]
set MIPI [file join $ROOT hw mipi_dsi_colorbar]
set RTL  [file join $MIPI rtl]
set IP   [file join $MIPI ip]
set XDC  [file join $ROOT vivado_font_vec constrs atk_mipi_dsi_colorbar.xdc]
set OPT_PRE [file join $ROOT scripts link_mipi_hs_pkt_opt_pre.tcl]

if {![file exists $XPR]} {
  puts "ERROR: missing work project $XPR"
  exit 1
}
if {![file exists $XDC]} {
  puts "ERROR: missing $XDC"
  exit 1
}

file mkdir $OUT
open_project $XPR
set_property ip_repo_paths [list $REPO [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild

proc add_once {path} {
  if {![file exists $path]} {
    puts "ERROR: missing $path"
    exit 1
  }
  if {[llength [get_files -quiet $path]] == 0} {
    add_files -norecurse $path
  }
}

# --- Colorbar RTL ---
set rtl_files [list \
  [file join $RTL mipi_dsi_colorbar.v] \
  [file join $RTL mipi_display.v] \
  [file join $RTL mipi_phy_io_tx.v] \
  [file join $RTL mipi_rd_id.v] \
  [file join $RTL lp_hs_delay_ctrl.v] \
  [file join $RTL lcm_init lcm_init.v] \
  [file join $RTL lcm_init lcm_reg_cfg.v] \
  [file join $RTL lcm_init esc_lpdt_tx.v] \
  [file join $RTL lcm_init lp_to_hs_clk.v] \
  [file join $RTL lcm_init mipi_dsi_rst_ctrl.v] \
  [file join $RTL lcm_init crc16_d8.v] \
  [file join $RTL lcm_init ecc.v] \
  [file join $RTL mipi_dsi_hs_pkt mipi_dsi_hs_pkt.v] \
  [file join $RTL system_mipi_wrapper.v] \
]
foreach f $rtl_files { add_once $f }
set_property include_dirs [list $RTL] [current_fileset]

# hs_pkt: stub .v (synth BB) + .edf (impl). DCP is zu4ev — do not use as project source.
foreach old [get_files -quiet *mipi_dsi_hs_pkt.dcp] {
  puts "Removing wrong-part hs_pkt DCP from project: $old"
  remove_files $old
}
set edf [file join $RTL mipi_dsi_hs_pkt mipi_dsi_hs_pkt.edf]
add_once $edf
puts "hs_pkt stub=[get_files -quiet *mipi_dsi_hs_pkt.v]"
puts "hs_pkt edf=[get_files -quiet *mipi_dsi_hs_pkt.edf]"

# --- Colorbar IPs (XCI); skip if already imported ---
# system_management_wiz omitted — M1b forces 720P (no VP/VN)
set xcis [list \
  [file join $IP clk_wiz_0 clk_wiz_0.xci] \
  [file join $IP rom_1024x8b_lcm_para rom_1024x8b_lcm_para.xci] \
  [file join $IP sync_fifo_256x32b sync_fifo_256x32b.xci] \
]
# Drop unused SYSMON IP from project if previously added
foreach old [get_files -quiet *system_management_wiz_0.xci] {
  puts "Removing unused SYSMON IP: $old"
  catch {remove_files $old}
}
foreach old [get_files -quiet *mipi_rd_id.v] {
  puts "Removing unused mipi_rd_id: $old"
  catch {remove_files $old}
}
foreach x $xcis {
  if {![file exists $x]} {
    puts "ERROR: missing IP $x"
    exit 1
  }
  set name [file rootname [file tail $x]]
  if {[llength [get_ips -quiet $name]]} {
    puts "IP already in project: $name — regenerate"
    set ipfile [get_files -quiet */$name.xci]
  } else {
    add_files -norecurse $x
    set ipfile [get_files $x]
  }
  if {$ipfile ne ""} {
    catch {upgrade_ip [get_ips -of_objects $ipfile]}
    generate_target all $ipfile
    catch {export_ip_user_files -of_objects $ipfile -no_script -sync -force -quiet}
  }
}

# --- Constraints ---
if {[llength [get_files -quiet $XDC]] == 0} {
  add_files -fileset constrs_1 -norecurse $XDC
}

# Ensure BD is present and wrapper HDL exists
open_bd_design [get_files system.bd]
validate_bd_design
save_bd_design
generate_target all [get_files system.bd]
make_wrapper -files [get_files system.bd] -top
set_property top system_mipi_wrapper [current_fileset]
update_compile_order -fileset sources_1
puts "TOP=[get_property top [current_fileset]]"

# Safety net: if EDF does not resolve BB, try cell-scoped DCP retarget (may warn)
if {[file exists $OPT_PRE]} {
  set_property STEPS.OPT_DESIGN.TCL.PRE $OPT_PRE [get_runs impl_1]
  puts "impl OPT_DESIGN.TCL.PRE=$OPT_PRE"
}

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
  puts "ERROR: impl/bitstream failed"
  exit 1
}

set bit_candidates [list \
  [file join $WORK user_led user_led.runs impl_1 system_mipi_wrapper.bit] \
  [file join $WORK user_led user_led.runs impl_1 system_wrapper.bit] \
]
set bit ""
foreach b $bit_candidates {
  if {[file exists $b]} {
    set bit $b
    break
  }
}
if {$bit eq ""} {
  puts "ERROR: missing bitstream under impl_1"
  exit 1
}
file copy -force $bit [file join $OUT font_vec_system_wrapper.bit]
file copy -force $bit [file join $OUT system_mipi_colorbar.bit]
catch {
  open_run impl_1
  write_hw_platform -fixed -include_bit -force -file [file join $OUT font_vec_system_wrapper.xsa]
}
puts "DONE M1b bit=$bit -> out/system_mipi_colorbar.bit (+ font_vec_system_wrapper.bit)"
exit
