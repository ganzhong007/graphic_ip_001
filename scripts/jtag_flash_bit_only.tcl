# Program PL only with ATK MIPI DSI colorbar bit (pure PL design).
# Usage:
#   set ::BITSTREAM {…/mipi_dsi_colorbar.bit}
#   source jtag_flash_bit_only.tcl

if {![info exists ::BITSTREAM]} {
  set SCRIPT_DIR [file dirname [file normalize [info script]]]
  set ::BITSTREAM [file normalize [file join $SCRIPT_DIR .. vivado_font_vec out mipi_dsi_colorbar.bit]]
}
if {![file exists $::BITSTREAM]} {
  puts "ERROR: missing $::BITSTREAM"
  exit 1
}
puts "BIT: $::BITSTREAM"

connect
after 500
targets -set -filter {name =~ "PSU*"}
catch {stop}
# Keep PS out of the way; just load PL
targets -set -filter {name =~ "PL*"}
puts "Programming FPGA…"
fpga -f $::BITSTREAM
after 1000
puts "DONE: ATK MIPI colorbar bit loaded (expect 720x1280 color bars if panel wired)"
disconnect
