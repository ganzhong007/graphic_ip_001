# OPT_DESIGN.TCL.PRE — only runs if hs_pkt is still a black box after EDF link
set cell [get_cells -quiet u_mipi_dsi_colorbar/u_mipi_dsi_hs_pkt]
if {$cell eq ""} {
  puts "link_hs_pkt: cell missing (ok if hierarchy renamed)"
  return
}
set is_bb 0
catch {set is_bb [get_property IS_BLACKBOX $cell]}
if {!$is_bb} {
  puts "link_hs_pkt: already resolved — skip DCP"
  return
}
set dcp {c:/Users/EDY/Documents/openproj001/vg/vg_font/hw/mipi_dsi_colorbar/rtl/mipi_dsi_hs_pkt/mipi_dsi_hs_pkt.dcp}
puts "link_hs_pkt: BB still open; attempting read_checkpoint -cell <- $dcp"
if {[catch {read_checkpoint -cell $cell $dcp} err]} {
  puts "link_hs_pkt: read_checkpoint failed: $err"
}
