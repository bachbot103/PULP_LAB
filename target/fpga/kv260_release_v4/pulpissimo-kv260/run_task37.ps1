param(
    [string]$VivadoExe = 'D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat',
    [string]$StageDir = 'C:\PULP_LAB_RUN\kv260_stage',
    [string]$OutputRoot = 'C:\PULP_LAB_RUN',
    [ValidateRange(1,32)][int]$Jobs = 4
)
$ErrorActionPreference = 'Stop'
$buildTcl = Join-Path $PSScriptRoot 'tcl\build_kv260_2022_2.tcl'
foreach ($requiredFile in @($VivadoExe, $buildTcl, (Join-Path $StageDir 'source_inventory.json'))) {
    if (-not (Test-Path -LiteralPath $requiredFile -PathType Leaf)) {
        throw "Missing input: $requiredFile"
    }
}
if (-not (Test-Path -LiteralPath $OutputRoot -PathType Container)) {
    throw "Output parent does not exist: $OutputRoot"
}
$out = Join-Path $OutputRoot ('kv260_impl_v4_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
if (Test-Path -LiteralPath $out) { throw "Choose another output directory: $out" }
Write-Host "Output: $out"
Write-Host "Log: $out.log"
& $VivadoExe -mode batch -source $buildTcl -nojournal -log "$out.log" -tclargs $StageDir $out $Jobs
$vivadoExitCode = $LASTEXITCODE

# Package existing diagnostic files on success OR on a Vivado failure.
$archiveItems = @()
foreach ($candidate in @((Join-Path $out 'reports'), (Join-Path $out 'bitstream_gate.txt'), "$out.log")) {
    if (Test-Path -LiteralPath $candidate) { $archiveItems += $candidate }
}
$reviewZip = "${out}_reports.zip"
if ($archiveItems.Count -gt 0) {
    Compress-Archive -LiteralPath $archiveItems -DestinationPath $reviewZip -ErrorAction Stop
    Write-Host "REPORTS_ZIP=$reviewZip"
}
if ($vivadoExitCode -ne 0) {
    if (Test-Path -LiteralPath "$out.log") { Get-Content -LiteralPath "$out.log" -Tail 50 }
    throw "Vivado failed or bitstream gate blocked. Send $reviewZip (or $out.log)."
}
$bit = Join-Path $out 'xilinx_kv260_pulpissimo.bit'
if (-not (Test-Path -LiteralPath $bit -PathType Leaf)) {
    throw "Vivado exited successfully but .bit is missing. Send $reviewZip."
}
Get-Content -LiteralPath (Join-Path $out 'reports\implementation_result.txt')
Write-Host "BITSTREAM=$bit"
Write-Host "HARDWARE_XSA=$(Join-Path $out 'pulpissimo_kv260.xsa')"
Write-Host 'Task 37 completed for the lab image. Board programming has not been performed.'
