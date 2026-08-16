param(
  [string]$Vivado = "C:\Xilinx\Vivado\2020.2\bin\vivado.bat"
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Pkg = Join-Path $PSScriptRoot "package_wp3d_ip.tcl"
$Bd  = Join-Path $PSScriptRoot "build_wp3d_add_bitstream.tcl"
if (-not (Test-Path $Vivado)) { throw "Vivado not found: $Vivado" }
& $Vivado -mode batch -source $Pkg
if ($LASTEXITCODE -ne 0) { throw "package_wp3d_ip failed" }
& $Vivado -mode batch -source $Bd
if ($LASTEXITCODE -ne 0) { throw "build_wp3d_add_bitstream failed" }
Write-Host "OK: bitstream updated with wp3d @ 0x80020000"
