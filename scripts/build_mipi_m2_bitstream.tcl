# M2: add ATK-style path into system.bd:
#   DDR (HP0) <- v_frmbuf_rd -> axis_subset_converter -> mipi_dsi
#   clk_wiz_mipi_dsi (195/195@90/65/48.75/10) from pl_clk0
# Removes M1b colorbar top; exports MIPI ports on system_wrapper.
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set WORK [file join $ROOT vivado_font_vec work]
set REPO [file join $ROOT hw ip_repo]
set OUT  [file join $ROOT vivado_font_vec out]
set XPR  [file join $WORK user_led user_led.xpr]
set XDC  [file join $ROOT vivado_font_vec constrs mipi_dsi_pins.xdc]

if {![file exists $XPR]} {
  puts "ERROR: missing $XPR"
  exit 1
}
file mkdir $OUT
open_project $XPR
set_property ip_repo_paths [list $REPO [file join $WORK ip_repo]] [current_project]
update_ip_catalog -rebuild

# Drop M1b colorbar HDL / constraints from sources (leave orphan XCIs alone)
foreach pat {
  */mipi_dsi_colorbar/rtl/*
  */system_mipi_wrapper.v
  *atk_mipi_dsi_colorbar.xdc
} {
  foreach f [get_files -quiet $pat] {
    puts "Removing M1b file: $f"
    catch {remove_files $f}
  }
}
# If top was system_mipi_wrapper, clear it before BD edits
catch {set_property top system_wrapper [current_fileset]}


open_bd_design [get_files system.bd]

# --- clk_wiz_mipi_dsi ---
if {[llength [get_bd_cells -quiet clk_wiz_mipi_dsi]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_mipi_dsi
  set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {99.999001} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {195.000} \
    CONFIG.CLKOUT2_USED {true} \
    CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {195.000} \
    CONFIG.CLKOUT2_REQUESTED_PHASE {90.000} \
    CONFIG.CLKOUT3_USED {true} \
    CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {65.000} \
    CONFIG.CLKOUT4_USED {true} \
    CONFIG.CLKOUT4_REQUESTED_OUT_FREQ {48.750} \
    CONFIG.CLKOUT5_USED {true} \
    CONFIG.CLKOUT5_REQUESTED_OUT_FREQ {10.000} \
    CONFIG.NUM_OUT_CLKS {5} \
    CONFIG.USE_LOCKED {true} \
    CONFIG.USE_RESET {true} \
    CONFIG.USE_DYN_RECONFIG {false} \
  ] [get_bd_cells clk_wiz_mipi_dsi]
} else {
  # Keep input freq in sync with PS pl_clk0 (~99.999001 MHz)
  set_property CONFIG.PRIM_IN_FREQ {99.999001} [get_bd_cells clk_wiz_mipi_dsi]
}
connect_bd_net -quiet [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins clk_wiz_mipi_dsi/clk_in1]
# Active-high reset from PS peripheral reset (inverted via util if needed)
# proc_sys_reset peripheral_reset is active-high
if {[llength [get_bd_pins -quiet clk_wiz_mipi_dsi/reset]]} {
  connect_bd_net -quiet [get_bd_pins rst_ps8_0_99M/peripheral_reset] [get_bd_pins clk_wiz_mipi_dsi/reset]
}

# Remove previous v_frmbuf_rd attempt (Windows MAX_PATH / HLS paths)
if {[llength [get_bd_cells -quiet v_frmbuf_rd_0]]} {
  puts "Deleting v_frmbuf_rd_0 (path-length workaround → axi_vdma)"
  catch {delete_bd_objs [get_bd_cells v_frmbuf_rd_0]}
}

# --- axi_vdma MM2S only ---
if {[llength [get_bd_cells -quiet axi_vdma_0]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:axi_vdma:6.3 axi_vdma_0
  set_property -dict [list \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {0} \
    CONFIG.c_num_fstores {1} \
    CONFIG.c_mm2s_genlock_mode {0} \
    CONFIG.c_m_axi_mm2s_data_width {64} \
    CONFIG.c_m_axis_mm2s_tdata_width {24} \
    CONFIG.c_mm2s_max_burst_size {16} \
    CONFIG.c_include_mm2s_dre {1} \
  ] [get_bd_cells axi_vdma_0]
}

# --- axis_subset_converter (BGR↔RGB like ATK) ---
if {[llength [get_bd_cells -quiet axis_subset_converter_mipi]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:axis_subset_converter:1.1 axis_subset_converter_mipi
  set_property -dict [list \
    CONFIG.S_TDATA_NUM_BYTES {3} \
    CONFIG.M_TDATA_NUM_BYTES {3} \
    CONFIG.TDATA_REMAP {tdata[15:8],tdata[7:0],tdata[23:16]} \
  ] [get_bd_cells axis_subset_converter_mipi]
}

# --- mipi_dsi ---
if {[llength [get_bd_cells -quiet mipi_dsi_0]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:user:mipi_dsi:1.0 mipi_dsi_0
  set_property -dict [list CONFIG.LANE_WIDTH {4}] [get_bd_cells mipi_dsi_0]
}

# AXIS path
connect_bd_intf_net -quiet [get_bd_intf_pins axi_vdma_0/M_AXIS_MM2S] \
  [get_bd_intf_pins axis_subset_converter_mipi/S_AXIS]
connect_bd_intf_net -quiet [get_bd_intf_pins axis_subset_converter_mipi/M_AXIS] \
  [get_bd_intf_pins mipi_dsi_0/S_AXIS]

# Clocks / resets for video path @ pl_clk0
foreach pin {
  axi_vdma_0/s_axi_lite_aclk
  axi_vdma_0/m_axi_mm2s_aclk
  axi_vdma_0/m_axis_mm2s_aclk
  axis_subset_converter_mipi/aclk
  mipi_dsi_0/s_axis_aclk
} {
  connect_bd_net -quiet [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins $pin]
}
foreach pin {
  axi_vdma_0/axi_resetn
  axis_subset_converter_mipi/aresetn
  mipi_dsi_0/s_axis_aresetn
} {
  connect_bd_net -quiet [get_bd_pins rst_ps8_0_99M/peripheral_aresetn] [get_bd_pins $pin]
}

# DSI clocks from clk_wiz
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/clk_out1] [get_bd_pins mipi_dsi_0/clk_hs]
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/clk_out2] [get_bd_pins mipi_dsi_0/clk_hs_90deg]
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/clk_out3] [get_bd_pins mipi_dsi_0/pixel_clk]
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/clk_out4] [get_bd_pins mipi_dsi_0/tx_byte_clk]
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/clk_out5] [get_bd_pins mipi_dsi_0/lp_cfg_clk]
connect_bd_net -quiet [get_bd_pins clk_wiz_mipi_dsi/locked] [get_bd_pins mipi_dsi_0/dsi_rst_n]

# Tie unused VP/VN (ID forced in RTL)
if {[llength [get_bd_cells -quiet xlconstant_mipi_vn]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_mipi_vn
  set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {0}] [get_bd_cells xlconstant_mipi_vn]
}
connect_bd_net -quiet [get_bd_pins xlconstant_mipi_vn/dout] [get_bd_pins mipi_dsi_0/vp]
connect_bd_net -quiet [get_bd_pins xlconstant_mipi_vn/dout] [get_bd_pins mipi_dsi_0/vn]

# AXI-Lite for VDMA on HPM0_LPD
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
  { Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_LPD} Slave {/axi_vdma_0/S_AXI_LITE} ddr_seg {Auto} intc_ip {/ps8_0_axi_periph} master_apm {0}} \
  [get_bd_intf_pins axi_vdma_0/S_AXI_LITE]

# MM2S master -> HP0 (share with font_vec / WP3D)
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config \
  [list Clk_master {/zynq_ultra_ps_e_0/pl_clk0} Clk_slave {/zynq_ultra_ps_e_0/pl_clk0} \
        Clk_xbar {/zynq_ultra_ps_e_0/pl_clk0} Master {/axi_vdma_0/M_AXI_MM2S} \
        Slave {/zynq_ultra_ps_e_0/S_AXI_HP0_FPD} ddr_seg {Auto} intc_ip {Auto} master_apm {0}] \
  [get_bd_intf_pins axi_vdma_0/M_AXI_MM2S]

# Export MIPI panel I/O
foreach p {mipi_dsi_rst_n mipi_dsi_bl mipi_dsi_clk_p mipi_dsi_clk_n} {
  if {[llength [get_bd_ports -quiet $p]] == 0} {
    make_bd_pins_external [get_bd_pins mipi_dsi_0/$p]
    set auto [get_bd_ports -quiet ${p}_0]
    if {$auto ne ""} {
      set_property name $p $auto
    }
  }
}
foreach p {mipi_dsi_data_p mipi_dsi_data_n} {
  if {[llength [get_bd_ports -quiet $p]] == 0} {
    make_bd_pins_external [get_bd_pins mipi_dsi_0/$p]
    set auto [get_bd_ports -quiet ${p}_0]
    if {$auto ne ""} {
      set_property name $p $auto
    }
  }
}

# IRQ: font_vec=0, wp3d=1, vdma=2
set irq_pin [get_bd_pins zynq_ultra_ps_e_0/pl_ps_irq0]
if {[llength [get_bd_cells -quiet xlconcat_irq]] == 0} {
  create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 xlconcat_irq
}
set_property -dict [list CONFIG.NUM_PORTS {3}] [get_bd_cells xlconcat_irq]
catch {delete_bd_objs [get_bd_nets -of_objects $irq_pin -quiet]}
catch {delete_bd_objs [get_bd_nets -of_objects [get_bd_pins font_vec_ip_0/irq] -quiet]}
catch {delete_bd_objs [get_bd_nets -of_objects [get_bd_pins wp3d_render_ip_0/irq] -quiet]}
catch {delete_bd_objs [get_bd_nets -of_objects [get_bd_pins axi_vdma_0/mm2s_introut] -quiet]}
connect_bd_net [get_bd_pins font_vec_ip_0/irq] [get_bd_pins xlconcat_irq/In0]
connect_bd_net [get_bd_pins wp3d_render_ip_0/irq] [get_bd_pins xlconcat_irq/In1]
connect_bd_net [get_bd_pins axi_vdma_0/mm2s_introut] [get_bd_pins xlconcat_irq/In2]
connect_bd_net [get_bd_pins xlconcat_irq/dout] $irq_pin

assign_bd_address
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *font_vec*}] {
  set_property offset 0x80010000 $s
  set_property range 64K $s
}
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *wp3d*}] {
  set_property offset 0x80020000 $s
  set_property range 64K $s
}
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] -filter {PATH =~ *vdma*}] {
  set_property offset 0x80030000 $s
  set_property range 64K $s
  puts "Mapped $s -> [get_property OFFSET $s]"
}

validate_bd_design
save_bd_design
generate_target all [get_files system.bd]
make_wrapper -files [get_files system.bd] -top -import
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

# Constraints: panel pins only (no AL8 colorbar clock)
foreach old [get_files -quiet *atk_mipi_dsi_colorbar.xdc] {
  remove_files $old
}
if {[llength [get_files -quiet $XDC]] == 0} {
  add_files -fileset constrs_1 -norecurse $XDC
}

puts "TOP=[get_property top [current_fileset]]"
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
file copy -force $bit [file join $OUT font_vec_system_wrapper.bit]
file copy -force $bit [file join $OUT system_mipi_m2.bit]
catch {
  open_run impl_1
  write_hw_platform -fixed -include_bit -force -file [file join $OUT font_vec_system_wrapper.xsa]
}
puts "DONE M2 bit=$bit -> out/system_mipi_m2.bit"
exit
