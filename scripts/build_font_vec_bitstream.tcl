# Replace breath_led with font_vec_ip in ATK 7_custom_ip BD, build bitstream + XSA
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set ATK  [file join $ROOT ref_atk_custom_ip 15EG 7_custom_ip]
set XPR  [file join $ATK user_led user_led.xpr]
set REPO [file join $ROOT hw ip_repo]
set OUT  [file join $ROOT vivado_font_vec out]
set WORK [file join $ROOT vivado_font_vec work]

file mkdir $OUT
file mkdir $WORK

if {![file exists $XPR]} {
  puts "ERROR: missing $XPR"
  exit 1
}

# Prepare work tree in PowerShell-friendly way: only Vivado pieces
puts "Preparing work project (Vivado sources only)..."
set SRC_UL [file join $ATK user_led]
set DST_UL [file join $WORK user_led]
file mkdir $DST_UL
foreach d {user_led.srcs user_led.gen user_led.hw user_led.ip_user_files} {
  set s [file join $SRC_UL $d]
  if {[file exists $s]} {
    if {[file exists [file join $DST_UL $d]]} { file delete -force [file join $DST_UL $d] }
    file copy -force $s [file join $DST_UL $d]
  }
}
file copy -force [file join $SRC_UL user_led.xpr] [file join $DST_UL user_led.xpr]
# Keep local ATK ip_repo (breath) for catalog resolution during open
if {[file exists [file join $WORK ip_repo]]} { file delete -force [file join $WORK ip_repo] }
file copy -force [file join $ATK ip_repo] [file join $WORK ip_repo]

open_project [file join $WORK user_led user_led.xpr]

# Point IP repos at our font_vec + keep local repo
set_property ip_repo_paths [list $REPO [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild

open_bd_design [get_files system.bd]

# Remove external LED port / breath_led cell
if {[llength [get_bd_cells -quiet breath_led_ip_0]]} {
  delete_bd_objs [get_bd_nets -of_objects [get_bd_pins breath_led_ip_0/led]]
  delete_bd_objs [get_bd_intf_nets -of_objects [get_bd_intf_pins breath_led_ip_0/S0_AXI]]
  # Keep clock/reset nets; delete cell
  delete_bd_objs [get_bd_cells breath_led_ip_0]
}
if {[llength [get_bd_ports -quiet led]]} {
  delete_bd_objs [get_bd_ports led]
}

# Ensure IRQ0 + HP0 FPD (PSU names GP2 -> S_AXI_HP0_FPD) enabled on PS
set ps [get_bd_cells zynq_ultra_ps_e_0]
set_property -dict [list \
  CONFIG.PSU__USE__IRQ0 {1} \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
] $ps
# Prefer 32-bit HP0 if the property exists on this PSIP version
catch {set_property CONFIG.PSU__SAXIGP2__DATA_WIDTH {32} $ps}

# Add font_vec IP
create_bd_cell -type ip -vlnv vg.com:user:font_vec_ip:1.0 font_vec_ip_0

# Connect clocks/resets (same as breath_led used)
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins font_vec_ip_0/s_axi_aclk]
connect_bd_net [get_bd_pins rst_ps8_0_99M/peripheral_aresetn] [get_bd_pins font_vec_ip_0/s_axi_aresetn]

# HP0 AXI clock must track pl_clk0 (appears as saxihp0_fpd_aclk once GP2 enabled)
set hp_clk [get_bd_pins -quiet zynq_ultra_ps_e_0/saxihp0_fpd_aclk]
if {$hp_clk eq ""} {
  set hp_clk [get_bd_pins -quiet zynq_ultra_ps_e_0/saxigp2_fpd_aclk]
}
if {$hp_clk eq ""} {
  puts "ERROR: HP0/GP2 aclk pin missing after enabling PSU__USE__S_AXI_GP2"
  exit 1
}
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] $hp_clk
puts "Connected HP0 clock pin: [get_property NAME $hp_clk]"

# Connect AXI-Lite — reuse existing interconnect M00
# After deleting breath_led, M00 may be free; connect smartly
if {[llength [get_bd_intf_pins -quiet ps8_0_axi_periph/M00_AXI]]} {
  connect_bd_intf_net [get_bd_intf_pins ps8_0_axi_periph/M00_AXI] [get_bd_intf_pins font_vec_ip_0/s_axi]
} else {
  apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
    { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_LPD} Slave {/font_vec_ip_0/s_axi} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} \
    [get_bd_intf_pins font_vec_ip_0/s_axi]
}

# Connect AXI4 master -> S_AXI_HP0_FPD (SmartConnect inserted as needed)
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
  [list Clk_master {/zynq_ultra_ps_e_0/pl_clk0} Clk_slave {/zynq_ultra_ps_e_0/pl_clk0} \
        Clk_xbar {/zynq_ultra_ps_e_0/pl_clk0} Master {/font_vec_ip_0/m_axi} \
        Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {Auto} master_apm {0}] \
  [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]

# Connect IRQ to PS IRQ0[0]
connect_bd_net [get_bd_pins font_vec_ip_0/irq] [get_bd_pins zynq_ultra_ps_e_0/pl_ps_irq0]

# Auto-assign then force Lite base 0x80010000 (HPM0_LPD aperture is 0x80000000+512M;
# skip 0x80000000 page — offset>0 there did not reach the slave)
assign_bd_address
set segs [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *font_vec*}]
puts "ADDR_SEGS=$segs"
foreach s $segs {
  set_property offset 0x80010000 $s
  set_property range 64K $s
  puts "Mapped $s -> [get_property OFFSET $s] / [get_property RANGE $s]"
}

# Ensure HP0 master can reach DDR low aperture
set msegs [get_bd_addr_segs -of_objects [get_bd_addr_spaces font_vec_ip_0/Data] -quiet]
puts "MASTER_SEGS=$msegs"
foreach s $msegs {
  puts "Master map $s offset=[get_property OFFSET $s] range=[get_property RANGE $s]"
}

validate_bd_design
save_bd_design

# Remove LED constraint if present
set xdc_files [get_files -quiet *.xdc]
foreach f $xdc_files {
  if {[string match *pin.xdc $f]} {
    set_property is_enabled false [get_files $f]
  }
}

make_wrapper -files [get_files system.bd] -top
# Ensure wrapper is top
set wrapper [get_files -quiet *system_wrapper.v]
if {$wrapper ne ""} {
  set_property top system_wrapper [current_fileset]
  update_compile_order -fileset sources_1
}

# Build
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
  puts "ERROR: impl/bitstream failed"
  exit 1
}

set bit [file join $WORK user_led user_led.runs impl_1 system_wrapper.bit]
if {![file exists $bit]} {
  puts "ERROR: missing bitstream $bit"
  exit 1
}
file copy -force $bit [file join $OUT font_vec_system_wrapper.bit]
open_run impl_1
write_hw_platform -fixed -include_bit -force -file [file join $OUT font_vec_system_wrapper.xsa]

# Address map dump
set hwh [glob -nocomplain [file join $WORK user_led user_led.gen sources_1 bd system hw_handoff *.hwh]]
if {$hwh ne ""} {
  file copy -force [lindex $hwh 0] [file join $OUT system.hwh]
}

puts "DONE bit=[file join $OUT font_vec_system_wrapper.bit]"
puts "DONE xsa=[file join $OUT font_vec_system_wrapper.xsa]"
puts "MAP: font_vec Lite @ 0x80010000, m_axi->HP0_FPD, IRQ0[0] -> GIC SPI 121"
exit
