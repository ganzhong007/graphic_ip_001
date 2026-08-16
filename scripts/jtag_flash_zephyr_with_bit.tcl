# PMUFW -> FSBL -> bit -> full psu_init -> Zephyr + optional BL31 (TF-A)
# Usage:
#   set ::ZEPHYR_ELF {...}
#   set ::BITSTREAM {...}
#   set ::BL31_ELF {...}   ;# optional
#   source jtag_flash_zephyr_with_bit.tcl

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT [file normalize [file join $SCRIPT_DIR ..]]

if {![info exists ::ZEPHYR_ELF]} {
  set ::ZEPHYR_ELF [file join $ROOT zephyr_atk_mpsoc_out font_vec_probe_zephyr.elf]
}
if {![info exists ::BITSTREAM]} {
  set ::BITSTREAM [file join $ROOT vivado_font_vec out font_vec_system_wrapper.bit]
}
if {![info exists ::BL31_ELF]} {
  set ::BL31_ELF [file join $ROOT zephyr_atk_mpsoc_out bl31.elf]
}
set PMUFW [file join $ROOT boot pmufw.elf]
set FSBL  [file join $ROOT boot fsbl.elf]
set PSUINIT [file join $ROOT vivado_font_vec out xsa_tmp psu_init.tcl]

foreach f [list $PMUFW $FSBL $::ZEPHYR_ELF $::BITSTREAM $PSUINIT] {
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
}

set HAVE_BL31 0
if {[file exists $::BL31_ELF]} {
  set HAVE_BL31 1
}

puts "BIT:    $::BITSTREAM"
puts "PMUFW:  $PMUFW"
puts "FSBL:   $FSBL"
puts "ZEPHYR: $::ZEPHYR_ELF"
puts "BL31:   $::BL31_ELF (have=$HAVE_BL31)"
puts "PSUINIT: $PSUINIT"

connect
after 1000

proc boot_jtag {} {
  targets -set -filter {name =~ "PSU*"}
  catch {stop}
  mwr 0xffca0010 0x0
  mwr 0xff5e0200 0x0100
  rst -system
}

boot_jtag
after 3000

targets -set -nocase -filter {name =~ "*PSU*"}
mask_write 0xFFCA0038 0x1C0 0x1C0
after 500

if {[catch {targets -set -nocase -filter {name =~ "MicroBlaze PMU"}}] == 0} {
  puts "Loading PMUFW"
  dow $PMUFW
  con
  after 2000
} else {
  puts "WARNING: PMU not visible"
}

targets -set -nocase -filter {name =~ "*APU*"}
mwr 0xffff0000 0x14000000
targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 500
puts "Loading FSBL"
dow $FSBL
after 1000
con
after 8000
catch {stop}
puts "FSBL finished"

puts "Programming FPGA bitstream"
targets -set -filter {name =~ "PL"}
fpga -f $::BITSTREAM
after 2000

puts "Full psu_init (PL MMIO apertures)"
targets -set -filter {name =~ "PSU*"}
source $PSUINIT
if {[catch {psu_init} err]} {
  puts "WARNING: psu_init: $err"
}
after 300
psu_ps_pl_reset_config
after 200
psu_ps_pl_isolation_removal
after 500

targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 500
puts "Loading Zephyr"
dow $::ZEPHYR_ELF
after 500
if {$HAVE_BL31} {
  puts "Loading BL31 (TF-A)"
  dow $::BL31_ELF
  after 500
}
con
after 5000
puts "pc=[rrd pc]"
puts "Done. UART @ 115200. font_vec @ 0x80010000 BL31=$HAVE_BL31"
exit
