connect
after 1000
targets -set -filter {name =~ "PSU*"}
catch {stop}
mwr 0xffca0010 0x0
mwr 0xff5e0200 0x0100
rst -system
after 3000
targets -set -nocase -filter {name =~ "*PSU*"}
mask_write 0xFFCA0038 0x1C0 0x1C0
after 500
set ROOT {C:/Users/EDY/Documents/openproj001/vg/vg_font}
set PMUFW [file join $ROOT boot pmufw.elf]
set FSBL [file join $ROOT boot fsbl.elf]
set BIT [file join $ROOT vivado_font_vec out font_vec_system_wrapper.bit]
set PSUINIT [file join $ROOT vivado_font_vec out xsa_tmp psu_init.tcl]
if {[catch {targets -set -nocase -filter {name =~ "MicroBlaze PMU"}}] == 0} {
  dow $PMUFW
  con
  after 2000
}
targets -set -nocase -filter {name =~ "*APU*"}
mwr 0xffff0000 0x14000000
targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 500
dow $FSBL
after 1000
con
after 8000
catch {stop}
targets -set -filter {name =~ "PL"}
fpga -f $BIT
after 2000
targets -set -filter {name =~ "PSU*"}
source $PSUINIT
psu_ps_pl_reset_config
after 200
psu_ps_pl_isolation_removal
after 500
puts "==== direct mrd PL via PSU ===="
targets -set -filter {name =~ "PSU*"}
if {[catch {puts [mrd 0x80000000 8]} err]} { puts "PSU mrd fail: $err" }
puts "==== direct mrd via A53 ===="
targets -set -nocase -filter {name =~ "*A53*#0"}
rst -proc
after 200
# park CPU in WFI loop at 0 so it does not interfere
mwr 0x0 0xd503207f
con
after 100
catch {stop}
if {[catch {puts [mrd 0x80000000 8]} err]} { puts "A53 mrd fail: $err" }
exit
