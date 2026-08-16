# Flash bitstream + Zephyr ELF (+ optional BL31) via Digilent JTAG-HS1 + xsdb
param(
  [string]$ZephyrElf = "",
  [string]$Bitstream = "",
  [string]$Bl31Elf = "",
  [string]$Xsdb = "C:\Xilinx\Vitis\2020.2\bin\xsdb.bat"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Tcl = Join-Path $PSScriptRoot "jtag_flash_zephyr_with_bit.tcl"

if (-not (Test-Path $Xsdb)) { throw "xsdb not found: $Xsdb" }
if (-not (Test-Path $Tcl)) { throw "TCL script not found: $Tcl" }

if ([string]::IsNullOrWhiteSpace($ZephyrElf)) {
  $ZephyrElf = Join-Path $Root "zephyr_atk_mpsoc_out\font_vec_probe_zephyr.elf"
}
if ([string]::IsNullOrWhiteSpace($Bitstream)) {
  $Bitstream = Join-Path $Root "vivado_font_vec\out\font_vec_system_wrapper.bit"
}
if ([string]::IsNullOrWhiteSpace($Bl31Elf)) {
  $Bl31Elf = Join-Path $Root "zephyr_atk_mpsoc_out\bl31.elf"
}
if (-not (Test-Path $ZephyrElf)) { throw "Zephyr ELF not found: $ZephyrElf" }
if (-not (Test-Path $Bitstream)) { throw "Bitstream not found: $Bitstream" }

$ElfUnix = ($ZephyrElf -replace '\\', '/')
$BitUnix = ($Bitstream -replace '\\', '/')
$Bl31Unix = ($Bl31Elf -replace '\\', '/')
$TclUnix = ($Tcl -replace '\\', '/')
Write-Host "xsdb:  $Xsdb"
Write-Host "tcl:   $TclUnix"
Write-Host "bit:   $BitUnix"
Write-Host "elf:   $ElfUnix"
Write-Host "bl31:  $Bl31Unix (exists=$(Test-Path $Bl31Elf))"
Write-Host "UART:  COM3 @ 115200"

& $Xsdb -eval "set ::ZEPHYR_ELF {$ElfUnix}; set ::BITSTREAM {$BitUnix}; set ::BL31_ELF {$Bl31Unix}; source {$TclUnix}"
