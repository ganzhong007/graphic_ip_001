# Add wp3d_render_ip to existing font_vec BD work tree and rebuild bit/XSA
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set WORK [file join $ROOT vivado_font_vec work]
set REPO [file join $ROOT hw ip_repo]
set OUT  [file join $ROOT vivado_font_vec out]
set XPR  [file join $WORK user_led user_led.xpr]

if {![file exists $XPR]} {
  puts "ERROR: missing work project $XPR — run build_font_vec_bitstream.tcl first"
  exit 1
}

file mkdir $OUT
open_project $XPR
set_property ip_repo_paths [list $REPO [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild

# Refresh existing WP3D cell to new repo revision if present
if {[llength [get_ips -quiet *wp3d_render_ip*]]} {
  catch {upgrade_ip [get_ips *wp3d_render_ip*] -sync}
  catch {generate_target all [get_files system.bd]}
}

open_bd_design [get_files system.bd]

# Create wp3d if missing
if {[llength [get_bd_cells -quiet wp3d_render_ip_0]] == 0} {
  create_bd_cell -type ip -vlnv vg.com:user:wp3d_render_ip:1.0 wp3d_render_ip_0
  connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins wp3d_render_ip_0/s_axi_aclk]
  connect_bd_net [get_bd_pins rst_ps8_0_99M/peripheral_aresetn] [get_bd_pins wp3d_render_ip_0/s_axi_aresetn]

  # Lite on HPM0_LPD interconnect
  apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
    { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_LPD} Slave {/wp3d_render_ip_0/s_axi} ddr_seg {Auto} intc_ip {/ps8_0_axi_periph} master_apm {0}} \
    [get_bd_intf_pins wp3d_render_ip_0/s_axi]

  # Master -> HP0 (share with font_vec via smartconnect)
  apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
    [list Clk_master {/zynq_ultra_ps_e_0/pl_clk0} Clk_slave {/zynq_ultra_ps_e_0/pl_clk0} \
          Clk_xbar {/zynq_ultra_ps_e_0/pl_clk0} Master {/wp3d_render_ip_0/m_axi} \
          Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {Auto} master_apm {0}] \
    [get_bd_intf_pins wp3d_render_ip_0/m_axi]
}

# IRQ: font_vec bit0, wp3d bit1 via xlconcat
set irq_pin [get_bd_pins -quiet zynq_ultra_ps_e_0/pl_ps_irq0]
if {$irq_pin eq ""} {
  puts "ERROR: pl_ps_irq0 missing"
  exit 1
}
# Disconnect existing single-source irq if needed
catch {
  set nets [get_bd_nets -of_objects $irq_pin -quiet]
  foreach n $nets {
    set_property -dict {} $n
    delete_bd_objs $n
  }
}
# Also disconnect font_vec irq net if dangling
catch {delete_bd_objs [get_bd_nets -of_objects [get_bd_pins font_vec_ip_0/irq] -quiet]}

if {[llength [get_bd_cells -quiet xlconcat_irq]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 xlconcat_irq
  set_property -dict [list CONFIG.NUM_PORTS {2}] [get_bd_cells xlconcat_irq]
}
connect_bd_net [get_bd_pins font_vec_ip_0/irq] [get_bd_pins xlconcat_irq/In0]
connect_bd_net [get_bd_pins wp3d_render_ip_0/irq] [get_bd_pins xlconcat_irq/In1]
connect_bd_net [get_bd_pins xlconcat_irq/dout] $irq_pin

assign_bd_address
# Force Lite maps
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *font_vec*}] {
  set_property offset 0x80010000 $s
  set_property range 64K $s
}
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *wp3d*}] {
  set_property offset 0x80020000 $s
  set_property range 64K $s
  puts "Mapped $s -> [get_property OFFSET $s]"
}

validate_bd_design
save_bd_design

make_wrapper -files [get_files system.bd] -top
set wrapper [get_files -quiet *system_wrapper.v]
if {$wrapper ne ""} {
  set_property top system_wrapper [current_fileset]
  update_compile_order -fileset sources_1
}

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  puts "ERROR: synth failed"
  exit 1
}
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
  puts "ERROR: impl failed"
  exit 1
}

set bit [file join $WORK user_led user_led.runs impl_1 system_wrapper.bit]
file copy -force $bit [file join $OUT font_vec_system_wrapper.bit]
open_run impl_1
write_hw_platform -fixed -include_bit -force -file [file join $OUT font_vec_system_wrapper.xsa]
puts "DONE bit+xsa; MAP wp3d Lite @ 0x80020000 IRQ1 (SPI90/GIC122)"
exit
