#!/usr/bin/env bash
# FyahOS — actualiza un sistema ya instalado con las últimas mejoras de GitHub
# (Optimizer, lanzador de juegos, panel Meta+G, análisis, red, Steam automático, arreglos).
# Uso:  curl -fsSL https://raw.githubusercontent.com/fyahpokemon/fyahos1.0/main/system/actualizar.sh | sudo bash
# No toca tus ajustes del Optimizer ni tus archivos personales.
set -uo pipefail
[[ $EUID -eq 0 ]] || { echo "Ejecútalo con sudo."; exit 1; }
REPO="${FYAHOS_REPO:-fyahpokemon/fyahos1.0}"
U="${SUDO_USER:-}"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
paso() { echo; echo "==> $*"; }

paso "Descargando la última versión de FyahOS"
curl -fsSL "https://codeload.github.com/$REPO/tar.gz/refs/heads/main" | tar -xz -C "$TMP" || { echo "No se pudo descargar."; exit 1; }
SRC=$(find "$TMP" -mindepth 1 -maxdepth 1 -type d | head -1)

paso "Paquetes necesarios"
apt-get install -y -q ethtool python3-dbus libnotify-bin pulseaudio-utils >/dev/null 2>&1 || echo "  (ethtool no disponible; se sigue sin él)"

paso "Archivos del sistema (red, servicios, instalador con doble clic, prioridades)"
find "$SRC/system/overlay" -name '.gitkeep' -delete 2>/dev/null
cp -a "$SRC/system/overlay/." /
chmod 755 /usr/bin/fyah-run-exe /usr/bin/fyah-instalar /usr/bin/fyah-volumen /usr/bin/fyah-bluetooth-rapido /usr/local/bin/steam /usr/lib/fyahos/red-nic 2>/dev/null
if [[ -f /usr/share/applications/steam.desktop ]]; then
  mkdir -p /usr/local/share/applications
  sed -E 's#^Exec=(/usr/games/|/usr/bin/)?steam#Exec=/usr/local/bin/steam#' /usr/share/applications/steam.desktop \
    > /usr/local/share/applications/steam.desktop
fi
update-mime-database /usr/share/mime >/dev/null 2>&1 || true
update-desktop-database -q /usr/share/applications 2>/dev/null || true

paso "Bluetooth para todo tipo de dispositivos (teclados, ratones, mandos, auriculares)"
bash "$SRC/system/bluetooth.sh"
systemctl restart bluetooth.service 2>/dev/null || true

paso "Arranque limpio (sin menú de GRUB)"
bash "$SRC/system/arranque-limpio.sh"

paso "FyahOS Optimizer y herramientas de juego"
DESTDIR="" bash "$SRC/optimizer/install.sh"
for f in kglobalshortcutsrc plasmaparc; do install -m644 "$SRC/theme/xdg/$f" "/etc/xdg/$f" 2>/dev/null || true; done

paso "Panel de rendimiento (MangoHud 32 y 64 bits)"
bash "$SRC/system/mangohud32.sh" >/dev/null 2>&1 || true
grep -q "lib32/libMangoHud_shim.so" /usr/bin/mangohud 2>/dev/null && echo "  MangoHud listo" || echo "  (MangoHud: revisar más tarde)"

paso "Activando servicios y ajustes"
systemctl daemon-reload
systemctl enable fyahos-x11-unix.service fyahos-cpu-profile.service >/dev/null 2>&1 || true
systemctl start fyahos-x11-unix.service >/dev/null 2>&1 || true
systemctl --global enable fyahos-steam-opciones.service fyahos-volumen.service fyahos-bluetooth-rapido.service >/dev/null 2>&1 || true
modprobe tcp_bbr 2>/dev/null; modprobe ntsync 2>/dev/null
sysctl --system >/dev/null 2>&1
udevadm control --reload 2>/dev/null; udevadm trigger --subsystem-match=net --action=add 2>/dev/null
systemctl reload NetworkManager 2>/dev/null || true

if [[ -n "$U" && "$U" != root ]]; then
  paso "Ajustes de tu usuario ($U)"
  H=$(getent passwd "$U" | cut -d: -f6)
  # Meta+G abre el panel de rendimiento (en vez de la vista de escritorios de KWin)
  if command -v kwriteconfig6 >/dev/null; then
    sudo -u "$U" HOME="$H" kwriteconfig6 --file kglobalshortcutsrc --group kwin --key "Grid View" "none,none,Grid View"
    sudo -u "$U" HOME="$H" kwriteconfig6 --file kglobalshortcutsrc --group services --group fyahos-hud.desktop --key _launch "Meta+G"
  fi
  # Volumen de 2 en 2
  command -v kwriteconfig6 >/dev/null && sudo -u "$U" HOME="$H" kwriteconfig6 --file plasmaparc --group General --key VolumeStep 2
  # Servicios de usuario nuevos o actualizados: en marcha ya, sin cerrar sesión
  UID_U=$(id -u "$U")
  if [[ -d /run/user/$UID_U ]]; then
    sudo -u "$U" XDG_RUNTIME_DIR=/run/user/$UID_U systemctl --user daemon-reload 2>/dev/null
    sudo -u "$U" XDG_RUNTIME_DIR=/run/user/$UID_U systemctl --user restart fyahos-volumen.service fyahos-bluetooth-rapido.service 2>/dev/null || true
  fi
  # Límites de FPS por juego de versiones antiguas (ahora manda siempre el Optimizer)
  rm -f "$H"/.config/fyahos/juegos/*.conf "$H/.config/fyahos/ultimo-fps"
  # Steam: fyah-juego en todos los juegos y descargas rápidas (si Steam está abierto, al cerrarlo)
  sudo -u "$U" HOME="$H" /usr/bin/fyah-steam-opciones 2>/dev/null || true
fi

echo
echo "FyahOS actualizado. Reinicia el equipo para que todo quede activo."
