<#
.SYNOPSIS
  Gathers the FlightSim Aide plugin and an aircraft's checklist for another X-Plane computer.

.DESCRIPTION
  Makes one folder for each place the files belong, named after the place with "-" for each "\" (the drive is left out):

    <X-Plane folder name>-Resources-plugins             flightsim_aide\64\win.xpl (the plugin)
    <X-Plane folder name>-Aircraft-<aircraft folder>    <aircraft>_clist.txt (the checklist, byte for byte, with any BOM)

  and a README.txt that says what to install and where to copy each folder. Copy the output folder to the other computer.

  The output folder is emptied first, but only when it is new, empty or already holds a README.txt from an earlier run.

.PARAMETER XPlane
  The X-Plane 12 folder to read from (for example "<X-Plane 12 folder>").

.PARAMETER Aircraft
  The aircraft's folder name under Aircraft (for example "Thranda_Pilatus_PC12").

.PARAMETER Checklist
  The checklist's file name in that folder (for example "Thranda_PC12_clist.txt").

.PARAMETER Out
  The folder to make the gathered folders in.

.EXAMPLE
  .\tools\platform\win\gather_xplane_install_files.ps1 -XPlane "<X-Plane 12 folder>" -Aircraft Thranda_Pilatus_PC12 `
    -Checklist Thranda_PC12_clist.txt -Out "<output folder>"
#>
param(
  [Parameter(Mandatory)][string]$XPlane,
  [Parameter(Mandatory)][string]$Aircraft,
  [Parameter(Mandatory)][string]$Checklist,
  [Parameter(Mandatory)][string]$Out
)
$ErrorActionPreference = 'Stop'

$plugin = Join-Path $XPlane 'Resources\plugins\flightsim_aide\64\win.xpl'
$list = Join-Path $XPlane "Aircraft\$Aircraft\$Checklist"
foreach ($f in $plugin, $list) {
  if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { throw "Missing: $f" }
}

if (Test-Path -LiteralPath $Out) {
  $held = @(Get-ChildItem -LiteralPath $Out -Force)
  if ($held.Count -gt 0 -and -not (Test-Path -LiteralPath (Join-Path $Out 'README.txt'))) {
    throw "$Out is not empty and has no README.txt from an earlier run; use a new or empty folder."
  }
  $held | Remove-Item -Recurse -Force
} else {
  New-Item -ItemType Directory -Path $Out | Out-Null
}

$xpName = Split-Path -Leaf $XPlane
$pluginDir = Join-Path $Out "$xpName-Resources-plugins\flightsim_aide\64"
$aircraftDir = Join-Path $Out "$xpName-Aircraft-$Aircraft"
New-Item -ItemType Directory -Path $pluginDir, $aircraftDir | Out-Null
Copy-Item -LiteralPath $plugin -Destination $pluginDir
Copy-Item -LiteralPath $list -Destination $aircraftDir

$readme = @"
FLIGHTSIM AIDE: FILES FOR THE X-PLANE COMPUTER

INSTALL THESE FIRST

 1. X-Plane 12.
 2. The aircraft these files are for: $Aircraft (its folder is Aircraft\$Aircraft in the X-Plane folder). The checklist uses that
    aircraft's own datarefs and does nothing useful with another one.
 3. Nothing else on this computer. The FlightSim Aide app runs on the tablet (or another device on the same network); it finds
    X-Plane by itself.

THEN COPY THE FILES

Copy each folder to the place in its name (the "-" is a "\"). Where the name starts with "$xpName", that is the folder X-Plane is
installed in on this computer.

 1. $xpName-Resources-plugins
        flightsim_aide\64\win.xpl  ->  $xpName\Resources\plugins\flightsim_aide\64\win.xpl
        This is the FlightSim Aide plugin: it serves the aircraft's checklist and the live values to the app. Close X-Plane
        before you copy it. If the plugin is already installed, this replaces it.
 2. $xpName-Aircraft-$Aircraft
        $Checklist  ->  $xpName\Aircraft\$Aircraft\
        Put it next to the aircraft's .acf file: the plugin looks for <aircraft>_clist.txt there. If the file starts with a
        byte-order mark (invisible bytes before the first "#"), leave it.

THEN CHECK IT

 1. Start X-Plane and load the aircraft.
 2. Plugins > Plugin Admin shows "FlightSim Aide" enabled, and Log.txt in the X-Plane folder has the line
    "flightsim_aide: listening on port 18086" (a port up to 18093 is also fine, if 18086 is taken).
 3. Windows Firewall: when it asks, allow X-Plane on private networks.
 4. Open the app on the tablet, on the same network (not a guest Wi-Fi or a VPN). It shows this aircraft's checklist.
    If it says "plugin not detected", check the firewall and the network. On this computer,
    http://127.0.0.1:18086/v1/hello answers with a short JSON text when the plugin works.
"@
Set-Content -LiteralPath (Join-Path $Out 'README.txt') -Value $readme -Encoding utf8

Write-Host "Gathered into $Out"
Get-ChildItem -LiteralPath $Out -Recurse -File | ForEach-Object {
  Write-Host ('  ' + $_.FullName.Substring($Out.Length + 1))
}
