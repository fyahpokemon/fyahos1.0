# FyahOS 1.0 — Gaming Edition

Sistema operativo para jugar, con escritorio al estilo Windows 11 y compatibilidad
con programas y juegos de Windows. Basado en **Kubuntu 26.04 LTS** (Plasma 6.6, Linux 7.0, Wayland).

## Qué incluye

| Área | Qué hace FyahOS |
|---|---|
| **Programas de Windows** | Doble clic en cualquier `.exe`, `.msi`, `.bat` o `.lnk` y se ejecuta con Wine Staging + DXVK + VKD3D-Proton (DirectX 9 a 12 sobre Vulkan). Lo que instales aparece en el menú inicio. |
| **Juegos** | Steam (Proton), Discord, Heroic (Epic/GOG), Lutris, Bottles, ProtonUp-Qt (Proton-GE), GameMode, MangoHud y Gamescope (FSR). |
| **FyahOS Optimizer** | En el primer arranque escanea CPU, GPU, RAM, discos y pantalla y aplica el perfil **Equilibrado** (o **Ligero** en equipos antiguos). Después puedes abrirlo, ver el porqué de cada ajuste, cambiar de perfil o tocar cada opción. |
| **Rendimiento** | Núcleo XanMod para tu CPU, zram con zstd, planificador de disco por tipo (NVMe/SSD/HDD), límites de memoria de Steam Deck, BBR, caché de shaders grande, sin snap, sin telemetría ni Akonadi. |
| **Aspecto** | Barra flotante centrada, menú inicio con el logo, tema oscuro rojo fuego, animación de arranque, menú GRUB, inicio de sesión y fondo de bloqueo propios. |

**Límite importante:** los juegos con antitrampas a nivel de núcleo (Valorant, Fortnite, algunos
Call of Duty, League of Legends) no funcionan en Linux. Consulta <https://www.protondb.com>.

## Cómo generar la ISO

Elige **una** de estas tres formas:

### A) Desde Windows (WSL) — la más directa
1. Clic derecho en `construir-iso-windows.ps1` → **Ejecutar con PowerShell**.
2. La primera vez instala WSL + Ubuntu: reinicia Windows, abre **Ubuntu** en el menú inicio,
   crea tu usuario y contraseña, y vuelve a ejecutar el script.
3. Tarda 1-2 horas (necesita ~40 GB libres en C: e internet). La ISO aparece en la carpeta `build`.

### B) En GitHub (gratis, sin instalar nada)
1. Crea un repositorio **público** en <https://github.com> y sube el contenido de esta carpeta (incluida `.github`).
2. **Actions → Construir ISO de FyahOS → Run workflow**.
3. En 1-2 horas descarga `FyahOS-iso` desde *Artifacts*.

### C) En un PC con Ubuntu/Debian
```bash
sudo apt install squashfs-tools xorriso wget rsync librsvg2-bin
sudo bash build/build-iso.sh       # genera build/FyahOS-1.0-amd64.iso
```

Después graba la ISO en un USB con **Rufus**, **Ventoy** o **balenaEtcher** y arranca desde él
(BIOS o UEFI, Secure Boot compatible). En el menú del USB hay un **modo compatibilidad**
para gráficas antiguas y otro para **cargar en RAM**.

## Jugar

- **Lanzador `fyah-juego`**: en Steam → Propiedades del juego → Opciones de lanzamiento, escribe `fyah-juego %command%`.
  Aplica según tu equipo resolución reducida con FSR (gráficas con Vulkan 1.3), límite de FPS, GameMode, NTSYNC
  y, en gráficas sin Vulkan 1.3, OpenGL optimizado. Para un juego concreto: `FYAH_ESCALA=50 FYAH_FPS=30 fyah-juego %command%`.
- **Análisis de partidas:** al cerrar un juego lanzado con `fyah-juego`, FyahOS explica la causa de las caídas
  (gráfica, procesador, temperatura, memoria o compilación de shaders) y ajusta ese juego para la próxima vez.
- **Panel de rendimiento: Meta + G** (tecla Windows + G). Cambia entre oculto → solo FPS → completo
  (FPS, gráfica de fluidez, CPU, GPU, temperaturas, RAM). Mayús derecha + F12 lo oculta al momento.

## Instalar programas

- **Programas de Windows (.exe, .msi):** doble clic, se ejecutan con la capa de compatibilidad.
- **Programas de Linux (.deb, .AppImage, Flatpak):** doble clic; el instalador de FyahOS pregunta, pide la
  contraseña en una ventana y avisa al terminar. Sin comandos.
- **Tienda Discover:** busca e instala aplicaciones con un clic.

## Requisitos del equipo

| | Mínimo (perfil Ligero) | Recomendado para jugar |
|---|---|---|
| Procesador | 64 bits, 2 núcleos (Core 2 Duo / Athlon 64 X2 o posterior) | 4 núcleos o más |
| RAM | 4 GB | 8-16 GB |
| Gráfica | Cualquiera con aceleración 3D (OpenGL 2.1+) | Con Vulkan (GTX 600+, Radeon HD 7000+, Intel HD 500+) |
| Disco | 40 GB (HDD válido) | SSD de 120 GB o más |

## Equipos antiguos

El Optimizer detecta un equipo modesto (≤4 GB de RAM, CPU de 2 núcleos o antigua, gráfica sin Vulkan
o disco duro mecánico con poca RAM) y aplica el perfil **Ligero**: escritorio sin animaciones ni
transparencias, indexador desactivado, zram al 100 %, CPU a máxima frecuencia, OpenGL (WineD3D) en
lugar de DXVK si no hay Vulkan, y juegos a 720p con FSR y 30-60 FPS.

## Estructura

```
branding/    logo (original PNG + SVG vectorial), PNG en todos los tamaños, fondos y scripts que los generan
optimizer/   FyahOS Optimizer (Python + Qt 6): hardware.py, advisor.py, applier.py, gui.py
system/      customize.sh (se ejecuta dentro de la imagen), listas de paquetes, archivos del sistema
theme/       escritorio estilo Windows 11, colores, Plymouth, GRUB, SDDM, Calamares
build/       build-iso.sh y test-vm.sh
web/         versión web de demostración (abre web/index.html con un servidor local)
.github/     construcción automática de la ISO en GitHub
```

## Fondos

- Escritorio: `branding/wallpapers/fyahos-desktop-original.png` (se recorta a 16:9 en 3 resoluciones).
- Bloqueo e inicio de sesión: `branding/wallpapers/fyahos-lockscreen.jpg`.
- Para regenerarlos: `python3 branding/tools/make_wallpapers.py branding/svg branding/wallpapers`.

## Optimizer desde la terminal (en FyahOS instalado)

```bash
fyah-optimizer scan                 # hardware detectado (JSON)
fyah-optimizer plan rendimiento     # ajustes recomendados para un perfil
sudo fyah-optimizer-helper auto     # volver a aplicar el perfil recomendado
```
