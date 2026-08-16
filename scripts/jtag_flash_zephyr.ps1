# Flash Zephyr hello_world (or any ELF) via Digilent JTAG-HS1 + xsdb
param(
  [string]$ZephyrElf = "",
  [string]$Xsdb = "C:\Xilinx\Vitis\2020.2\bin\xsdb.bat"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Tcl = Join-Path $PSScriptRoot "jtag_flash_zephyr.tcl"

if (-not (Test-Path $Xsdb)) {
  throw "xsdb not found: $Xsdb"
}
if (-not (Test-Path $Tcl)) {
  throw "TCL script not found: $Tcl"
}

if ([string]::IsNullOrWhiteSpace($ZephyrElf)) {
  $ZephyrElf = Join-Path $Root "zephyr_atk_mpsoc_out\zephyr_hello_zynqmp_apu.elf"
}
if (-not (Test-Path $ZephyrElf)) {
  throw "Zephyr ELF not found: $ZephyrElf"
}

$ElfUnix = ($ZephyrElf -replace '\\', '/')
Write-Host "xsdb:  $Xsdb"
Write-Host "tcl:   $Tcl"
Write-Host "elf:   $ElfUnix"
Write-Host "UART:  COM3 @ 115200 (open a terminal before flash)"

& $Xsdb -eval "set ::ZEPHYR_ELF {$ElfUnix}; source {$($Tcl -replace '\\','/')}"
