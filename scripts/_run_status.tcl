open_project C:/Users/EDY/Documents/openproj001/vg/vg_font/vivado_font_vec/work/user_led/user_led.xpr
foreach r [get_runs] {
  puts "[get_property NAME $r] STATUS=[get_property STATUS $r] PROGRESS=[get_property PROGRESS $r]"
}
exit
