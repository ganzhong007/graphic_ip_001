# Package font_vec_ip into hw/ip_repo/font_vec_ip_1.0
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set REPO [file join $ROOT hw ip_repo font_vec_ip_1.0]
set TMP  [file join $ROOT vivado_font_vec pkg_tmp]

file mkdir $TMP
create_project pkg_font_vec $TMP -part xczu15eg-ffvb1156-2-i -force
set_property target_language Verilog [current_project]

add_files -norecurse [list \
  [file join $REPO hdl font_vec_ip_v1_0.v] \
  [file join $REPO hdl font_vec_ip_p0.v] \
]
update_compile_order -fileset sources_1
set_property top font_vec_ip_v1_0 [current_fileset]

ipx::package_project -root_dir $REPO -vendor vg.com -library user -taxonomy /UserIP -import_files -force
set core [ipx::current_core]
set_property name font_vec_ip $core
set_property version 1.0 $core
set_property display_name {Font Vector IP P1e adaptive flat} $core
set_property description {P1e adaptive FLAT_TOL + coverage AA + flatten + EE + P0 fill + IRQ} $core
set_property company_url {https://localhost} $core
set_property supported_families {zynquplus Production} $core

catch {ipx::associate_bus_interfaces -busif s_axi -clock s_axi_aclk $core}
catch {ipx::associate_bus_interfaces -busif m_axi -clock s_axi_aclk $core}
# Ensure ASSOCIATED_BUSIF lists both interfaces
catch {
  set clkif [ipx::get_bus_interfaces s_axi_aclk -of_objects $core]
  set_property value {s_axi:m_axi} [ipx::get_bus_parameters ASSOCIATED_BUSIF -of_objects $clkif]
}

# Master address space so BD can map HP0 -> DDR
catch {
  if {[llength [ipx::get_address_spaces Data -of_objects $core]] == 0} {
    ipx::add_address_space Data $core
  }
  set_property range {0x100000000} [ipx::get_address_spaces Data -of_objects $core]
  set_property width {32} [ipx::get_address_spaces Data -of_objects $core]
  set_property master_address_space_ref Data [ipx::get_bus_interfaces m_axi -of_objects $core]
}

set_property core_revision 7 $core
ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::save_core $core
close_project

puts "PACKAGED: $REPO"
exit
