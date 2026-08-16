connect
after 1000
targets -set -filter {name =~ "PSU*"}; catch {stop}
mwr 0xffca0010 0x0; mwr 0xff5e0200 0x0100; rst -system; after 3000
targets -set -nocase -filter {name =~ "*PSU*"}; mask_write 0xFFCA0038 0x1C0 0x1C0; after 500
set ROOT {C:/Users/EDY/Documents/openproj001/vg/vg_font}
set PMUFW [file join $ROOT boot pmufw.elf]
set FSBL [file join $ROOT boot fsbl.elf]
set BIT [file join $ROOT vivado_font_vec out font_vec_system_wrapper.bit]
set PROBE [file join $ROOT zephyr_atk_mpsoc_out font_vec_probe_asm.elf]
set PSUINIT [file join $ROOT vivado_font_vec out xsa_tmp psu_init.tcl]
if {[catch {targets -set -nocase -filter {name =~ "MicroBlaze PMU"}}] == 0} { dow $PMUFW; con; after 2000 }
targets -set -nocase -filter {name =~ "*APU*"}; mwr 0xffff0000 0x14000000
targets -set -nocase -filter {name =~ "*A53*#0"}; rst -proc; after 500; dow $FSBL; after 1000; con; after 8000; catch {stop}
targets -set -filter {name =~ "PL"}; fpga -f $BIT; after 2000
targets -set -filter {name =~ "PSU*"}; source $PSUINIT; psu_ps_pl_reset_config; after 200; psu_ps_pl_isolation_removal; after 500
targets -set -nocase -filter {name =~ "*A53*#0"}; rst -proc; after 500
mwr 0x00100000 0 12
dow $PROBE; con; after 2000; catch {stop}
puts "ID=[lindex [mrd 0x00100000] 1] VER=[lindex [mrd 0x00100004] 1] OFF40=[lindex [mrd 0x00100008] 1] MARK=[lindex [mrd 0x00100014] 1]"
puts "SCTLR_before=[lindex [mrd 0x00100020] 1] SCTLR_after=[lindex [mrd 0x00100024] 1] CurrentEL=[lindex [mrd 0x00100028] 1]"
exit
