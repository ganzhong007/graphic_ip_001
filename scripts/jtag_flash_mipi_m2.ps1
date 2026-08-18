# Flash M2 combined bit (frmbuf + mipi_dsi in BD) then optional Zephyr ELF
param(
  [string]$Bitstream = "",
  [string]$ZephyrElf = "",
  [string]$Xsdb = "C:\Xilinx\Vitis\2020.2\bin\xsdb.bat"
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($Bitstream)) {
  $Bitstream = Join-Path $Root "vivado_font_vec\out\system_mipi_m2.bit"
  if (-not (Test-Path $Bitstream)) {
    $Bitstream = Join-Path $Root "vivado_font_vec\out\font_vec_system_wrapper.bit"
  }
}
if ([string]::IsNullOrWhiteSpace($ZephyrElf)) {
  $ZephyrElf = Join-Path $Root "zephyr_atk_mpsoc_out\mipi_m2_probe_zephyr.elf"
}
$BitUnix = ($Bitstream -replace '\\', '/')
Write-Host "bit: $BitUnix"
if (Test-Path $ZephyrElf) {
  Write-Host "elf: $ZephyrElf"
  & (Join-Path $PSScriptRoot "jtag_flash_zephyr_with_bit.ps1") -Bitstream $Bitstream -ZephyrElf $ZephyrElf
} else {
  Write-Host "No Zephyr ELF yet — bit only"
  $Tcl = Join-Path $PSScriptRoot "jtag_flash_bit_only.tcl"
  $TclUnix = ($Tcl -replace '\\', '/')
  & $Xsdb -eval "set ::BITSTREAM {$BitUnix}; source {$TclUnix}"
}
