# Wait for Digilent/PSU then run standard flash (M12)
connect
after 3000
set ready 0
for {set i 0} {$i < 30} {incr i} {
  set n [llength [targets]]
  puts "enum try=$i targets=$n"
  if {$n > 0} {
    if {[catch {targets -set -filter {name =~ "PSU*"}}] == 0} {
      puts "PSU ready"
      set ready 1
      break
    }
  }
  after 1000
}
if {$ready == 0} {
  puts "ERROR: PSU never appeared"
  disconnect
  exit 1
}
disconnect
after 1000
source {C:/Users/EDY/Documents/openproj001/vg/vg_font/scripts/jtag_flash_zephyr_with_bit.tcl}
