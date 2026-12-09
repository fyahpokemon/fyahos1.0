# FyahOS — construir la ISO desde Windows usando WSL2 (Ubuntu).
# Uso: clic derecho en este archivo -> "Ejecutar con PowerShell"
#      (o en una terminal:  powershell -ExecutionPolicy Bypass -File .\construir-iso-windows.ps1)
# La primera vez instala WSL + Ubuntu (pide permisos de administrador y reiniciar).
$ErrorActionPreference = "Stop"
$proyecto = $PSScriptRoot
$salida   = Join-Path $proyecto "build"

function Paso($t) { Write-Host "`n[FyahOS] $t" -ForegroundColor DarkYellow }

# 1. ¿Está WSL con Ubuntu?
$distros = (wsl.exe -l -q 2>$null) -replace "`0", "" | Where-Object { $_ -match "Ubuntu" }
if (-not $distros) {
    Paso "Instalando WSL y Ubuntu (necesita administrador). Cuando termine, REINICIA Windows,"
    Write-Host "         abre 'Ubuntu' desde el menú inicio para crear tu usuario y vuelve a ejecutar este script."
    Start-Process wsl.exe -ArgumentList "--install -d Ubuntu" -Verb RunAs -Wait
    exit
}
$distro = ($distros | Select-Object -First 1).Trim()

# 2. Copiar el proyecto dentro de Linux (en el disco de Windows la construcción falla y va muy lenta)
Paso "Copiando el proyecto a WSL ($distro)"
$rutaLinux = (wsl.exe -d $distro wslpath -a "$proyecto").Trim()
$rutaSalida = (wsl.exe -d $distro wslpath -a "$salida").Trim()
$script = @"
set -e
rm -rf ~/fyahos && cp -r '$rutaLinux' ~/fyahos && cd ~/fyahos
find . -type f \( -name '*.sh' -o -name '*.py' -o -name VERSION \) -exec sed -i 's/\r`$//' {} +
echo '[FyahOS] Instalando herramientas (te pedira tu contrasena de Ubuntu)'
sudo apt-get update -q && sudo apt-get install -y -q squashfs-tools xorriso wget rsync librsvg2-bin
sudo bash build/build-iso.sh
mkdir -p '$rutaSalida' && cp build/FyahOS-*.iso build/FyahOS-*.iso.sha256 '$rutaSalida/'
"@
# Se guarda como script de Linux (UTF-8 sin BOM, saltos LF) y se ejecuta dentro de WSL
$tmp = Join-Path $salida "_wsl-build.sh"
New-Item -ItemType Directory -Force -Path $salida | Out-Null
[IO.File]::WriteAllText($tmp, ($script -replace "`r`n", "`n"), (New-Object Text.UTF8Encoding $false))
Paso "Construyendo la ISO (1-2 horas; necesita ~40 GB libres e internet)"
wsl.exe -d $distro -- bash "$rutaSalida/_wsl-build.sh"
if ($LASTEXITCODE -ne 0) { Write-Host "`nLa construcción falló. Copia el error de arriba y pásaselo a Claude." -ForegroundColor Red; exit 1 }
Paso "¡Listo! La ISO está en: $salida"
explorer.exe $salida
