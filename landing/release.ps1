<#
.SYNOPSIS
  Publica la última versión de la app en la landing de Qbolá.

.DESCRIPTION
  Flujo de un solo comando para subir una versión nueva. Hace, en orden:
    1. Lee la versión desde pubspec.yaml.
    2. Compila el APK release (salvo -SkipBuild).
    3. Copia el APK a landing/assets/downloads/ (carpeta local, no versionada).
    4. Borra los APK anteriores de esa carpeta.
    5. Publica el APK como asset de un GitHub Release con el tag v<version>
       (crea el release, o reemplaza el asset si ya existía).
    6. Actualiza en landing/index.html la URL de descarga, la versión y el tamaño.
    7. Hace commit y push para que Netlify redespliegue.

  El APK NO se guarda en el repositorio: se sirve desde GitHub Releases. Así el
  historial de git no crece con cada versión (esa era la acumulación a evitar).
  El número de versión sale de `version:` en pubspec.yaml (parte semántica,
  sin el sufijo +build). Para publicar con otra versión, usa -Version.

  Requisitos: git configurado con un remoto 'origin' en GitHub, y el CLI 'gh'
  instalado y autenticado (gh auth login).

.EXAMPLE
  .\landing\release.ps1
  Compila, publica el release, actualiza la web y hace commit y push.

.EXAMPLE
  .\landing\release.ps1 -SkipBuild -SkipPush
  Reutiliza el APK ya compilado y no toca git (deja los cambios locales).

.EXAMPLE
  .\landing\release.ps1 -Version 1.0.2
  Publica forzando la versión 1.0.2.
#>
[CmdletBinding()]
param(
  # Fuerza una versión concreta. Si se omite, se lee de pubspec.yaml.
  [string]$Version,

  # No compila: reutiliza build/app/outputs/flutter-apk/app-release.apk.
  [switch]$SkipBuild,

  # No hace commit ni push. Deja los cambios en el árbol de trabajo.
  [switch]$SkipPush,

  # Mensaje de commit. Por defecto: "landing: publicar app v<version>".
  [string]$CommitMessage
)

$ErrorActionPreference = 'Stop'

# Que los mensajes con acentos se vean bien en la consola.
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# --- Rutas -------------------------------------------------------------
# landing/ es la carpeta del script; la raíz del proyecto está un nivel arriba.
$landingDir   = $PSScriptRoot
$projectRoot  = Split-Path -Parent $landingDir
$downloadsDir = Join-Path $landingDir 'assets\downloads'
$indexPath    = Join-Path $landingDir 'index.html'
$pubspecPath  = Join-Path $projectRoot 'pubspec.yaml'
$apkSource    = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-release.apk'

# UTF-8 sin BOM, tanto para leer como para escribir index.html.
# Importante: Get-Content/Set-Content usan la codificación ANSI por defecto en
# Windows PowerShell 5.1 y corromperían los acentos y el carácter "·".
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Step($message) { Write-Host "==> $message" -ForegroundColor Cyan }
function Write-Ok($message)   { Write-Host "    $message" -ForegroundColor Green }
function Write-Warn($message) { Write-Host "    $message" -ForegroundColor Yellow }

# --- 1. Versión --------------------------------------------------------
if (-not $Version) {
  $line = Select-String -Path $pubspecPath -Pattern '^\s*version:\s*([0-9]+\.[0-9]+\.[0-9]+)' |
          Select-Object -First 1
  if (-not $line) { throw "No se pudo leer 'version:' en $pubspecPath" }
  $Version = $line.Matches[0].Groups[1].Value
}

if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {
  throw "Versión inválida '$Version'. Se espera el formato X.Y.Z."
}

$tag        = "v$Version"
$assetName  = "qbola-android-$Version.apk"
$assetPath  = Join-Path $downloadsDir $assetName

Write-Step "Publicando Qbolá $tag"

# --- 2. Repositorio de GitHub -----------------------------------------
# El enlace de descarga apunta a GitHub Releases, así que necesitamos el
# slug 'propietario/repo'. Se obtiene del remoto 'origin'.
$originUrl = (& git -C $projectRoot config --get remote.origin.url) 2>$null
if ($LASTEXITCODE -ne 0 -or -not $originUrl) {
  throw "No hay remoto 'origin' en el repositorio. Créalo y añádelo: git remote add origin https://github.com/<usuario>/<repo>.git"
}
if ($originUrl -notmatch 'github\.com[:/](?<slug>[^/]+/[^/]+?)(\.git)?/?$') {
  throw "El remoto 'origin' no parece de GitHub: $originUrl"
}
$slug = $Matches['slug']
Write-Ok "Repositorio: $slug"

# El CLI 'gh' es necesario para crear el release y subir el APK.
& gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
  throw "El CLI 'gh' no está autenticado. Ejecuta: gh auth login"
}

# --- 3. Compilar -------------------------------------------------------
if ($SkipBuild) {
  Write-Warn "Compilación omitida (-SkipBuild)."
} else {
  Write-Step "Compilando APK release..."
  Push-Location $projectRoot
  try {
    & flutter build apk --release
    if ($LASTEXITCODE -ne 0) { throw "flutter build apk falló (código $LASTEXITCODE)." }
  } finally {
    Pop-Location
  }
}

if (-not (Test-Path $apkSource)) {
  throw "No existe el APK esperado: $apkSource"
}

# --- 4. Copiar el APK a la carpeta local ------------------------------
New-Item -ItemType Directory -Force -Path $downloadsDir | Out-Null
Copy-Item $apkSource $assetPath -Force
$sizeMb = [math]::Round((Get-Item $assetPath).Length / 1MB)
Write-Ok "APK preparado: $assetName (~$sizeMb MB)"

# --- 5. Borrar APK anteriores de la carpeta local ---------------------
$removed = 0
Get-ChildItem -Path $downloadsDir -Filter 'qbola-android-*.apk' -File |
  Where-Object { $_.Name -ne $assetName } |
  ForEach-Object {
    Remove-Item $_.FullName -Force
    Write-Warn "Eliminado local anterior: $($_.Name)"
    $removed++
  }
if ($removed -eq 0) { Write-Ok "No había APK anteriores que borrar." }

# --- 6. Publicar el APK en GitHub Releases ----------------------------
Write-Step "Publicando el APK en GitHub Releases ($tag)..."
Push-Location $projectRoot
try {
  & gh release view $tag *> $null
  if ($LASTEXITCODE -eq 0) {
    Write-Warn "El release $tag ya existe; se reemplaza el asset."
    & gh release upload $tag $assetPath --clobber
    if ($LASTEXITCODE -ne 0) { throw "gh release upload falló." }
  } else {
    & gh release create $tag $assetPath --title "Qbolá $tag" --notes "APK de Qbolá $Version para Android."
    if ($LASTEXITCODE -ne 0) { throw "gh release create falló." }
  }
} finally {
  Pop-Location
}

$downloadUrl = "https://github.com/$slug/releases/download/$tag/$assetName"
Write-Ok "Descarga: $downloadUrl"

# --- 7. Actualizar index.html -----------------------------------------
$html = [System.IO.File]::ReadAllText($indexPath, $utf8NoBom)

# Coincide con el href local antiguo y con la URL absoluta de un release previo.
$patternLink = 'href="[^"]*qbola-android-[^"]*\.apk"'
$linkCount = ([regex]::Matches($html, $patternLink)).Count
if ($linkCount -eq 0) { throw "No se encontró ningún enlace al APK en index.html." }
$html = [regex]::Replace($html, $patternLink, "href=`"$downloadUrl`"")

$html = [regex]::Replace($html, '(<span data-apk-version>)[^<]*(</span>)', "`${1}$Version`${2}")
$html = [regex]::Replace($html, '(<span data-apk-size>)[^<]*(</span>)', "`${1}~$sizeMb MB`${2}")

# Escribe en UTF-8 sin BOM.
[System.IO.File]::WriteAllText($indexPath, $html, $utf8NoBom)

Write-Ok "index.html actualizado: $linkCount enlace(s), versión $Version, ~$sizeMb MB."

# --- 8. Commit y push -------------------------------------------------
if ($SkipPush) {
  Write-Step "Cambios locales listos (-SkipPush). Revisa y sube cuando quieras:"
  Write-Host "    git -C `"$projectRoot`" add -- landing/index.html" -ForegroundColor White
  Write-Host "    git -C `"$projectRoot`" commit -m `"landing: publicar app $tag`"" -ForegroundColor White
  Write-Host "    git -C `"$projectRoot`" push" -ForegroundColor White
} else {
  if (-not $CommitMessage) { $CommitMessage = "landing: publicar app $tag" }
  Write-Step "Git: commit y push"

  # Solo se versiona el HTML: el APK es un asset del release, no va en git.
  & git -C $projectRoot add -- 'landing/index.html'
  if ($LASTEXITCODE -ne 0) { throw "git add falló." }

  & git -C $projectRoot commit -m $CommitMessage
  if ($LASTEXITCODE -ne 0) { throw "git commit falló (¿no hay cambios que commitear?)." }

  & git -C $projectRoot push
  if ($LASTEXITCODE -ne 0) { throw "git push falló." }

  Write-Ok "Push completado. Netlify desplegará automáticamente."
}
