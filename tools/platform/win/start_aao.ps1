# Starts Axis and Ohs (AAO) as administrator, for the MSFS companion and for use by hand.
# Windows shows its permission question (UAC) on this PC; the person at the PC approves it.
# Does nothing when AAO's web API (port 43380) already answers.
# The companion runs it when the app asks (POST /v1/aao-start). It takes no input from the app.
# Usage: start_aao.ps1 [-Exe <path to the AAO program>]
param([string]$Exe = '')
$ErrorActionPreference = 'Stop'

$running = $false
try {
  $client = New-Object System.Net.Sockets.TcpClient
  $running = $client.ConnectAsync('127.0.0.1', 43380).Wait(500) -and $client.Connected
  $client.Close()
} catch { $running = $false }
if ($running) { Write-Output 'AAO is already running.'; exit 0 }

if ($Exe -eq '') {
  # MSFS 2024 first, then MSFS 2020.
  $candidates = @(
    "$env:ProgramFiles\LorbyAxisAndOhs_MSFS24\LorbyAxisAndOhs_MSFS2024.exe",
    "$env:ProgramFiles\LorbyAxisAndOhs_MSFS\LorbyAxisAndOhs_MSFS.exe"
  )
  $Exe = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $Exe -or -not (Test-Path $Exe)) { Write-Error 'The AAO program was not found.'; exit 2 }

Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -Verb RunAs
Write-Output "Started $Exe"
