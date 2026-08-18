# Flash combined font_vec/WP3D + MIPI colorbar bitstream (M1b)
param(
  [string]$Bitstream = "",
  [string]$Xsdb = "C:\Xilinx\Vitis\2020.2\bin\xsdb.bat"
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Tcl = Join-Path $PSScriptRoot "jtag_flash_bit_only.tcl"
if ([string]::IsNullOrWhiteSpace($Bitstream)) {
  $Bitstream = Join-Path $Root "vivado_font_vec\out\system_mipi_colorbar.bit"
  if (-not (Test-Path $Bitstream)) {
    $Bitstream = Join-Path $Root "vivado_font_vec\out\font_vec_system_wrapper.bit"
  }
}
if (-not (Test-Path $Xsdb)) { throw "xsdb not found: $Xsdb" }
if (-not (Test-Path $Bitstream)) { throw "bit not found: $Bitstream" }
$BitUnix = ($Bitstream -replace '\\', '/')
$TclUnix = ($Tcl -replace '\\', '/')
Write-Host "xsdb: $Xsdb"
Write-Host "bit:  $BitUnix"
Write-Host "Expect: MIPI color bars (PS IPs present; press AM4 if reset needed)"
& $Xsdb -eval "set ::BITSTREAM {$BitUnix}; source {$TclUnix}"
