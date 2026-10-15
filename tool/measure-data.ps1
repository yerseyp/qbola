<#
.SYNOPSIS
  Mide el consumo REAL de datos de Qbolá en un dispositivo Android (por UID).

.DESCRIPTION
  Lee `dumpsys netstats --uid <uid>` y extrae los bytes del UID de la app desde
  dos fuentes:
    * `mAppUidStatsMap` (mapa BPF, **en vivo**): total rx/tx del app. Es la
      fuente principal: no espera a que se cierre la sesión.
    * El historial por red (`ident=...` con buckets `rb`/`tb`): permite separar
      **WiFi** de **móvil** (solo en dispositivos reales).
  Incluye TLS, cabeceras HTTP y reintentos: es la verdad del sistema.

  Flujo de una medición:
    1. `.\tool\measure-data.ps1 -Serial <s> -Mark`   -> fija la línea base.
    2. Haz la prueba (una acción por vez).
    3. `.\tool\measure-data.ps1 -Serial <s>`         -> consumo de la prueba.

  La línea base se guarda en `$env:TEMP\qbola_data_baseline.json`.

.EXAMPLE
  .\tool\measure-data.ps1 -Serial emulator-5554 -Mark
  .\tool\measure-data.ps1 -Serial emulator-5554
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Serial,
  [int]$Uid = 0,
  [string]$Package = 'com.qbola.qbola',
  [switch]$Mark
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }

$baselinePath = Join-Path $env:TEMP 'qbola_data_baseline.json'

function Resolve-Uid([string]$serial, [string]$package) {
  $line = (& $adb -s $serial shell cmd package list packages -U) |
    Select-String -SimpleMatch $package | Select-Object -First 1
  if (-not $line) { throw "No se encontró el paquete $package en $serial." }
  if ($line.Line -match 'uid:(\d+)') { return [int]$Matches[1] }
  throw "No se pudo leer el UID de $package."
}

# Devuelve @{ live=@{rx;tx}; wifi=@{rx;tx}; mobile=@{rx;tx} }.
function Read-Usage([string]$serial, [int]$uid) {
  $lines = & $adb -s $serial shell dumpsys netstats --uid $uid
  $wifiRx = 0L; $wifiTx = 0L; $mobRx = 0L; $mobTx = 0L
  $liveRx = 0L; $liveTx = 0L; $liveRxPkts = 0L; $liveTxPkts = 0L
  $bucketNet = ''
  $inApp = $false
  foreach ($line in $lines) {
    # Cabecera de sección (p. ej. "mAppUidStatsMap:"): solo nos interesa esa.
    if ($line -match '^\s*(m\w+):') {
      $inApp = ($Matches[1] -eq 'mAppUidStatsMap')
      continue
    }
    # Tabla BPF en vivo: "  <uid> rxBytes rxPkts txBytes txPkts".
    if ($inApp -and $line -match "^\s*$uid\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s*$") {
      $liveRx = [long]$Matches[1]
      $liveRxPkts = [long]$Matches[2]
      $liveTx = [long]$Matches[3]
      $liveTxPkts = [long]$Matches[4]
      continue
    }
    # Historial por red: "ident=[...] uid=<uid> set=..."
    if ($line -match "uid=$uid\b") {
      if ($line -match 'type=WIFI' -or $line -match 'transports=\{1\}' -or $line -match 'wifiNetworkKey') {
        $bucketNet = 'wifi'
      } elseif ($line -match 'type=MOBILE' -or $line -match 'transports=\{0\}') {
        $bucketNet = 'mobile'
      } else {
        $bucketNet = 'other'
      }
      continue
    }
    if ($line -match 'st=\d+\s+rb=(\d+)\s+rp=\d+\s+tb=(\d+)') {
      $rx = [long]$Matches[1]; $tx = [long]$Matches[2]
      switch ($bucketNet) {
        'wifi'   { $wifiRx += $rx; $wifiTx += $tx }
        'mobile' { $mobRx += $rx; $mobTx += $tx }
      }
    }
  }
  return @{
    live   = @{ rx = $liveRx; tx = $liveTx; rxPkts = $liveRxPkts; txPkts = $liveTxPkts }
    wifi   = @{ rx = $wifiRx; tx = $wifiTx }
    mobile = @{ rx = $mobRx; tx = $mobTx }
  }
}

function Format-Bytes([long]$bytes) {
  if ($bytes -lt 1024) { return "$bytes B" }
  $kb = $bytes / 1024
  if ($kb -lt 1024) { return ('{0:N1} KB' -f $kb) }
  $mb = $kb / 1024
  if ($mb -lt 1024) { return ('{0:N2} MB' -f $mb) }
  return ('{0:N2} GB' -f ($mb / 1024))
}

if ($Uid -le 0) { $Uid = Resolve-Uid $Serial $Package }

$now = Read-Usage $Serial $Uid

Write-Host "Qbola - consumo de datos (uid $Uid) - $Serial" -ForegroundColor Cyan

if ($Mark) {
  $now | ConvertTo-Json -Depth 4 | Set-Content -Path $baselinePath -Encoding UTF8
  Write-Host "  Linea base guardada." -ForegroundColor Green
}

$base = $null
if (Test-Path $baselinePath) {
  $base = Get-Content $baselinePath -Raw | ConvertFrom-Json
}

function Delta([long]$now, [string]$net, [string]$dir) {
  if ($null -eq $base) { return $now }
  return $now - [long]$base.$net.$dir
}

$label = if ($null -ne $base) { 'desde la linea base' } else { 'acumulado' }
Write-Host "  ($label)" -ForegroundColor DarkGray

$liveRx = Delta $now.live.rx 'live' 'rx'
$liveTx = Delta $now.live.tx 'live' 'tx'
Write-Host ("  Total  ->  {0}   ^ {1}" -f (Format-Bytes $liveRx), (Format-Bytes $liveTx)) -ForegroundColor White

# Paquetes: permite separar media (muchos paquetes pequeños) de señalización
# (pocos paquetes) al comparar con los contadores de WebRTC.
if ($null -ne $base) {
  $liveRxPkts = Delta $now.live.rxPkts 'live' 'rxPkts'
  $liveTxPkts = Delta $now.live.txPkts 'live' 'txPkts'
  Write-Host ("  Paquetes ->  {0}   ^ {1}" -f $liveRxPkts, $liveTxPkts) -ForegroundColor DarkGray
}

$wifiRx = Delta $now.wifi.rx 'wifi' 'rx'
$wifiTx = Delta $now.wifi.tx 'wifi' 'tx'
$mobRx  = Delta $now.mobile.rx 'mobile' 'rx'
$mobTx  = Delta $now.mobile.tx 'mobile' 'tx'
if (($wifiRx + $wifiTx + $mobRx + $mobTx) -gt 0) {
  Write-Host ("  WiFi   ->  {0}   ^ {1}" -f (Format-Bytes $wifiRx), (Format-Bytes $wifiTx))
  Write-Host ("  Movil  ->  {0}   ^ {1}" -f (Format-Bytes $mobRx), (Format-Bytes $mobTx)) -ForegroundColor Yellow
}
