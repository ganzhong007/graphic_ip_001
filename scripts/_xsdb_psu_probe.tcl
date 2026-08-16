connect
after 2000
puts "==== targets ===="
targets
puts "==== select PSU ===="
targets -set -nocase -filter {name =~ "*PSU*"}
puts "current ok"
mwr 0xffca0010 0x0
puts "mwr ok"
exit
