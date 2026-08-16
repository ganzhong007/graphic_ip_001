# Package IP then build bitstream for ATK ZU15EG + font_vec_ip
param(
  [switch]$SkipPackage,
  [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Vivado = "C:\Xilinx\Vivado\2020.2\bin\vivado.bat"
if (-not (Test-Path $Vivado)) { throw "Vivado not found: $Vivado" }

$logDir = Join-Path $Root "vivado_font_vec\logs"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

if (-not $SkipPackage) {
  Write-Host "=== Packaging font_vec_ip ==="
  & $Vivado -mode batch -source (Join-Path $PSScriptRoot "package_font_vec_ip.tcl") `
    -log (Join-Path $logDir "package.log") -journal (Join-Path $logDir "package.jou")
  if ($LASTEXITCODE -ne 0) { throw "package failed exit=$LASTEXITCODE" }
}

if (-not $SkipBuild) {
  Write-Host "=== Building bitstream (synth+impl; often 20-60+ min) ==="
  & $Vivado -mode batch -source (Join-Path $PSScriptRoot "build_font_vec_bitstream.tcl") `
    -log (Join-Path $logDir "build.log") -journal (Join-Path $logDir "build.jou")
  if ($LASTEXITCODE -ne 0) { throw "build failed exit=$LASTEXITCODE" }
}

Write-Host "Outputs under: $(Join-Path $Root 'vivado_font_vec\out')"
Get-ChildItem (Join-Path $Root "vivado_font_vec\out") -ErrorAction SilentlyContinue |
  Format-Table Name, Length, LastWriteTime
