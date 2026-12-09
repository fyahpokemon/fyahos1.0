# FyahOS — notas para Claude

Proyecto de una distribución Linux para gaming (remaster de Kubuntu 26.04 LTS) con escritorio
estilo Windows 11, compatibilidad con programas de Windows (Wine/Proton) y un optimizador propio.
El usuario habla español: responde en español.

## Objetivo habitual: generar la ISO

- La ISO solo se puede construir en Linux (chroot, mount, squashfs). Si el usuario está en Windows:
  1. Comprueba si tiene WSL con Ubuntu: `wsl -l -v`. Si no, que ejecute `construir-iso-windows.ps1`
     (instala WSL; requiere reiniciar y crear usuario en Ubuntu).
  2. El proyecto debe copiarse **dentro** del sistema de archivos de WSL (`~/fyahos`), nunca
     construirse desde `/mnt/c/...` (build-iso.sh lo impide a propósito).
  3. Comando: `sudo bash build/build-iso.sh` (necesita sudo, ~40 GB y 1-2 h).
- Alternativa sin Linux: workflow `.github/workflows/build-iso.yml` en un repo público de GitHub.
- Ejecuta siempre los scripts con `bash script.sh` (en Windows se pierde el bit de ejecución).
- Los archivos deben tener saltos de línea LF (`.gitattributes`, `.editorconfig`); build-iso.sh
  los normaliza al empezar, pero si `build-iso.sh` falla con `$'\r': command not found`,
  ejecuta antes: `sed -i 's/\r$//' build/build-iso.sh`.

## Piezas

- `build/build-iso.sh`: descarga la ISO de Kubuntu (detecta la versión puntual en SHA256SUMS),
  extrae, hace chroot y ejecuta `system/customize.sh`, recomprime y regenera la ISO con xorriso (replay).
- `system/customize.sh`: repos (Mozilla, XanMod, WineHQ), paquetes (`packages.list` obligatorios,
  `packages-optional.list` tolerantes a fallos), Flatpak, limpieza, overlay, Optimizer y tema.
- `optimizer/`: Python + PySide6. `hardware.py` (detección), `advisor.py` (perfiles equilibrado,
  rendimiento, calidad, ligero), `applier.py` (escribe configs; lista blanca de valores),
  `gui.py`, servicio de primer arranque `fyahos-firstboot.service`.
- `theme/install.sh`: logo, fondos, look-and-feel `org.fyahos.desktop`, Plymouth, GRUB, SDDM, Calamares.
- `web/`: demo web (HTML estático) del escritorio y el Optimizer.

## Probar sin construir la ISO

```bash
cd optimizer && python3 -m fyah_optimizer.cli scan
python3 -m fyah_optimizer.cli plan ligero
python3 -c "from fyah_optimizer.cli import helper; helper(['auto','--root','/tmp/prueba'])"
```

## Si la construcción falla

Lo más probable: un paquete de `packages.list` que no existe en esta versión de Ubuntu
(muévelo a `packages-optional.list`), un repositorio externo caído (XanMod, WineHQ, Mozilla) o
falta de espacio. Lee el último mensaje `==>` del log para saber en qué paso estaba.
