# Build SD BOOT.BIN for MIPI M12 AuraCore showcase (ZynqMP + TF-A + Zephyr).
# Requires: Vitis/Vivado 2020.2 bootgen on PATH or under C:\Xilinx.
param(
	[string]$OutDir = "",
	[string]$Bootgen = ""
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $OutDir) { $OutDir = Join-Path $Root "boot\out" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if (-not $Bootgen) {
	$candidates = @(
		"C:\Xilinx\Vitis\2020.2\bin\bootgen.bat",
		"C:\Xilinx\Vivado\2020.2\bin\bootgen.bat",
		"bootgen.bat",
		"bootgen"
	)
	foreach ($c in $candidates) {
		if ($c -match '[\\/]' -and (Test-Path $c)) { $Bootgen = $c; break }
		$cmd = Get-Command $c -EA SilentlyContinue
		if ($cmd) { $Bootgen = $cmd.Source; break }
	}
}
if (-not $Bootgen) { throw "bootgen not found" }

$bif = Join-Path $Root "boot\auracore_mipi_m12.bif"
$outBin = Join-Path $OutDir "BOOT.BIN"
$required = @(
	(Join-Path $Root "boot\pmufw.elf"),
	(Join-Path $Root "boot\fsbl.elf"),
	(Join-Path $Root "vivado_font_vec\out\system_mipi_m2.bit"),
	(Join-Path $Root "zephyr_atk_mpsoc_out\bl31.elf"),
	(Join-Path $Root "zephyr_atk_mpsoc_out\mipi_m12_probe_zephyr.elf")
)
foreach ($f in $required) {
	if (-not (Test-Path $f)) { throw "missing $f" }
}

Write-Host "bootgen: $Bootgen"
Write-Host "bif:     $bif"
Write-Host "out:     $outBin"

Push-Location $Root
try {
	& $Bootgen -arch zynqmp -image $bif -w on -o $outBin
	if ($LASTEXITCODE -ne 0) { throw "bootgen exit $LASTEXITCODE" }
} finally {
	Pop-Location
}

$fi = Get-Item $outBin
Write-Host ("DONE BOOT.BIN size={0:N0} bytes" -f $fi.Length)
Write-Host "Copy to SD card FAT32 root as BOOT.BIN, set boot mode to SD, power-cycle."
Write-Host "Expect UART COM3 @ 115200: PASS: mipi M12 auracore on panel"
