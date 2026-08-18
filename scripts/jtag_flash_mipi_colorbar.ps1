# Flash ATK MIPI DSI colorbar bitstream (PL-only) via Digilent JTAG-HS1
param(
  [string]$Bitstream = "",
  [string]$Xsdb = "C:\Xilinx\Vitis\2020.2\bin\xsdb.bat"
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Tcl = Join-Path $PSScriptRoot "jtag_flash_bit_only.tcl"
if ([string]::IsNullOrWhiteSpace($Bitstream)) {
  $Bitstream = Join-Path $Root "vivado_font_vec\out\mipi_dsi_colorbar.bit"
}
if (-not (Test-Path $Xsdb)) { throw "xsdb not found: $Xsdb" }
if (-not (Test-Path $Bitstream)) { throw "bit not found: $Bitstream" }
$BitUnix = ($Bitstream -replace '\\', '/')
$TclUnix = ($Tcl -replace '\\', '/')
Write-Host "xsdb: $Xsdb"
Write-Host "bit:  $BitUnix"
Write-Host "Panel: ATK MIPI 720P — expect color bars after ~1s"
& $Xsdb -eval "set ::BITSTREAM {$BitUnix}; source {$TclUnix}"
