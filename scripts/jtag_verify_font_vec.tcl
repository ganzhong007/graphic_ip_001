# FSBL -> bit -> full psu_init (required for PL MMIO beyond word0) -> probe
set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT [file normalize [file join $SCRIPT_DIR ..]]
set BIT    [file join $ROOT vivado_font_vec out font_vec_system_wrapper.bit]
set PMUFW  [file join $ROOT boot pmufw.elf]
set FSBL   [file join $ROOT boot fsbl.elf]
set PROBE  [file join $ROOT zephyr_atk_mpsoc_out font_vec_probe_asm.elf]
set PSUINIT [file join $ROOT vivado_font_vec out xsa_tmp psu_init.tcl]

foreach f [list $BIT $PMUFW $FSBL $PROBE $PSUINIT] {
  if {![file exists $f]} { puts "ERROR: missing $f"; exit 1 }
}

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
puts "FSBL done"

puts "Programming bitstream..."
targets -set -filter {name =~ "PL"}
fpga -f $BIT
after 2000

# Critical: stock FSBL alone is not enough after a new bit.
# Full psu_init programs apertures so offsets >0 reach the AXI slave.
puts "Full psu_init + PS-PL isolation removal"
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
mwr 0x00100000 0 7
puts "Loading probe"
dow $PROBE
after 200
con
after 2000
if {[catch {stop} err]} {
  puts "stop failed: $err"
  catch {rst -proc}
  after 300
} else {
  puts "probe halted ok, pc=[rrd pc]"
}

puts "==== DDR scratch @ 0x00100000 ===="
set id  [lindex [mrd 0x00100000] 1]
set ver [lindex [mrd 0x00100004] 1]
set s0  [lindex [mrd 0x00100008] 1]
set s1  [lindex [mrd 0x0010000C] 1]
set pf  [lindex [mrd 0x00100010] 1]
set mk  [lindex [mrd 0x00100014] 1]
set opa [lindex [mrd 0x00100018] 1]
puts "ID=$id VER=$ver STATUS0=$s0 STATUS1=$s1 PERF=$pf MARK=$mk OPA_RB=$opa"

set pass 1
if {$id ne "46564543" && $id ne "0x46564543"} {
  puts "FAIL: expected ID 46564543"; set pass 0
}
if {$ver ne "00010000" && $ver ne "0x00010000"} {
  puts "FAIL: expected VER 00010000"; set pass 0
}
if {$opa ne "A5A5A5A5" && $opa ne "0xA5A5A5A5"} {
  puts "FAIL: expected OPA readback A5A5A5A5"; set pass 0
}
if {$s1 ne "00000002" && $s1 ne "0x00000002"} {
  puts "FAIL: expected STATUS1 DONE(2) after START"; set pass 0
}
if {$pf eq "00000000" || $pf eq "0x00000000" || $pf eq ""} {
  puts "FAIL: expected PERF > 0"; set pass 0
}
if {$mk ne "A5A5A5A5" && $mk ne "0xA5A5A5A5"} {
  puts "FAIL: expected MARK A5A5A5A5"; set pass 0
}
if {$pass} {
  puts "PASS: FVEC ID/VER/OPA/START/DONE/PERF/MARK OK"
} else {
  puts "FAIL: register path incomplete (see above)"
}
exit
