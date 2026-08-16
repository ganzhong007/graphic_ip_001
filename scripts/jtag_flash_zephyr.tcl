# JTAG boot: PMUFW -> FSBL -> Zephyr (A53#0) for ATK-MPSoC / ZU15EG
# Usage (from xsdb):
#   source jtag_flash_zephyr.tcl
# Or set ELF path first:
#   set ::ZEPHYR_ELF {C:/path/to/zephyr.elf}
#   source jtag_flash_zephyr.tcl

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT [file normalize [file join $SCRIPT_DIR ..]]

if {![info exists ::ZEPHYR_ELF]} {
  set ::ZEPHYR_ELF [file join $ROOT zephyr_atk_mpsoc_out zephyr_hello_zynqmp_apu.elf]
}
set PMUFW [file join $ROOT boot pmufw.elf]
set FSBL  [file join $ROOT boot fsbl.elf]

foreach f [list $PMUFW $FSBL $::ZEPHYR_ELF] {
  if {![file exists $f]} {
    puts "ERROR: missing $f"
    exit 1
  }
}

puts "PMUFW:  $PMUFW"
puts "FSBL:   $FSBL"
puts "ZEPHYR: $::ZEPHYR_ELF"

connect
after 1000

proc boot_jtag {} {
  targets -set -filter {name =~ "PSU*"}
  catch {stop}
  # Enable JTAG boot mode override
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
# Release A53 from reset vector redirect
mwr 0xffff0000 0x14000000
targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 500
puts "Loading FSBL"
dow $FSBL
after 1000
con
after 6000
catch {stop}
puts "FSBL finished"

targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 1000
puts "Loading Zephyr"
dow $::ZEPHYR_ELF
after 500
puts "Verify DRAM @0x0:"
mrd 0x0 4
puts "con"
con
after 4000
puts "pc=[rrd pc]"
targets
puts "Done. Watch UART @ 115200 for Zephyr banner."
exit
