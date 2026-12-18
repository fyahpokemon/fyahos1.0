#!/usr/bin/env bash
# Instala la identidad visual de FyahOS: logo, iconos, fondos, escritorio estilo Windows 11,
# arranque (Plymouth + GRUB), inicio de sesión (SDDM) e instalador (Calamares).
# Se ejecuta como root dentro del chroot de la ISO o en un sistema ya instalado.
set -euo pipefail
T="$(cd "$(dirname "$0")" && pwd)"
B="$T/../branding"

echo "-> Logo e iconos"
install -d /usr/share/fyahos/branding
cp "$B"/svg/*.svg "$B"/png/*.png /usr/share/fyahos/branding/
for s in 16 22 24 32 48 64 128 256 512; do
  install -Dm644 "$B/png/icons/fyahos-$s.png" "/usr/share/icons/hicolor/${s}x${s}/apps/fyahos.png"
  install -Dm644 "$B/png/icons/fyahos-$s.png" "/usr/share/icons/hicolor/${s}x${s}/apps/fyahos-windows.png"
  install -Dm644 "$B/png/icons/fyahos-$s.png" "/usr/share/icons/hicolor/${s}x${s}/apps/distributor-logo.png"
done
install -Dm644 "$B/svg/fyahos-emblem.svg" /usr/share/icons/hicolor/scalable/apps/fyahos.svg
install -Dm644 "$B/svg/fyahos-emblem.svg" /usr/share/icons/hicolor/scalable/apps/distributor-logo.svg
install -Dm644 "$B/png/fyahos-logo-1024.png" /usr/share/pixmaps/fyahos.png
gtk-update-icon-cache -q -f /usr/share/icons/hicolor 2>/dev/null || true

echo "-> Fondos de escritorio y de bloqueo"
W=/usr/share/wallpapers/FyahOS
install -d "$W/contents/images"
for r in 1920x1080 2560x1440 3840x2160; do
  install -m644 "$B/wallpapers/fyahos-desktop-$r.jpg" "$W/contents/images/$r.jpg"
done
cat > "$W/metadata.json" <<'EOF'
{ "KPlugin": { "Id": "FyahOS", "Name": "FyahOS", "Authors": [{ "Name": "FyahOS" }], "License": "Todos los derechos reservados" } }
EOF
L=/usr/share/wallpapers/FyahOS-Bloqueo
install -d "$L/contents/images"
install -m644 "$B/wallpapers/fyahos-lockscreen.jpg" "$L/contents/images/3840x2160.jpg"
cat > "$L/metadata.json" <<'EOF'
{ "KPlugin": { "Id": "FyahOS-Bloqueo", "Name": "FyahOS — Bloqueo", "Authors": [{ "Name": "FyahOS" }], "License": "CC-BY-SA-4.0" } }
EOF

echo "-> Escritorio estilo Windows 11"
install -Dm644 "$T/colors/FyahOS.colors" /usr/share/color-schemes/FyahOS.colors
rm -rf /usr/share/plasma/look-and-feel/org.fyahos.desktop
cp -r "$T/lnf/org.fyahos.desktop" /usr/share/plasma/look-and-feel/
# Ajustes por defecto para todos los usuarios nuevos (y la sesión live).
# También en /etc/skel: Kubuntu antepone sus propios valores a /etc/xdg mediante XDG_CONFIG_DIRS.
install -d /etc/xdg /etc/skel/.config
for f in "$T"/xdg/*; do
  install -m644 "$f" "/etc/xdg/$(basename "$f")"
  install -m644 "$f" "/etc/skel/.config/$(basename "$f")"
done

echo "-> Pantalla de inicio de sesión (SDDM)"
install -d /etc/sddm.conf.d
rm -f /etc/sddm.conf.d/10-fyahos.conf
# "zz-": SDDM lee los archivos en orden alfabético y el último manda (Kubuntu trae los suyos)
cat > /etc/sddm.conf.d/zz-fyahos.conf <<'EOF'
[Theme]
Current=breeze
CursorTheme=breeze_cursors

[General]
Numlock=on
EOF
for th in /usr/share/sddm/themes/*/; do
  [[ -f "$th/theme.conf" ]] || continue
  cat > "$th/theme.conf.user" <<'EOF'
[General]
background=/usr/share/wallpapers/FyahOS-Bloqueo/contents/images/3840x2160.jpg
type=image
EOF
done

echo "-> Animación de arranque (Plymouth)"
rm -rf /usr/share/plymouth/themes/fyahos
cp -r "$T/plymouth/fyahos" /usr/share/plymouth/themes/
if command -v update-alternatives >/dev/null; then
  update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
    /usr/share/plymouth/themes/fyahos/fyahos.plymouth 200
  update-alternatives --set default.plymouth /usr/share/plymouth/themes/fyahos/fyahos.plymouth
fi
# build-iso.sh regenera el initramfs con el tema dentro

echo "-> Menú de arranque (GRUB)"
G=/boot/grub/themes/fyahos
install -d "$G" /etc/default/grub.d
cp "$T"/grub/fyahos/* "$G/"
if command -v grub-mkfont >/dev/null && [[ -f /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf ]]; then
  grub-mkfont -s 18 -o "$G/dejavu-18.pf2" /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf
fi
cat > /etc/default/grub.d/80-fyahos-theme.cfg <<EOF
GRUB_DISTRIBUTOR="FyahOS"
GRUB_THEME="$G/theme.txt"
GRUB_GFXMODE=auto
# Inicio limpio: sin menú ni cuenta atrás (Esc o Mayús al encender lo muestran si hace falta).
# Si hay otro sistema instalado (p. ej. Windows), GRUB muestra el menú igualmente para poder elegir.
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=0
GRUB_RECORDFAIL_TIMEOUT=0
EOF

echo "-> Instalador (Calamares)"
if [[ -d /etc/calamares ]]; then
  CB=/etc/calamares/branding/fyahos
  orig="$(ls -d /etc/calamares/branding/*/ 2>/dev/null | grep -v fyahos | head -n1 || true)"
  rm -rf "$CB"; install -d "$CB"
  [[ -n "$orig" ]] && cp -a "$orig." "$CB/"
  install -m644 "$B/png/fyahos-logo-1024.png" "$CB/logo.png"
  install -m644 "$B/png/icons/fyahos-128.png" "$CB/icon.png"
  install -m644 "$B/wallpapers/fyahos-desktop-1920x1080.jpg" "$CB/welcome.png"
  python3 - "$CB/branding.desc" <<'EOF'
import re, sys
p = sys.argv[1]
try:
    s = open(p).read()
except OSError:
    s = "---\ncomponentName: fyahos\nstrings: {}\nimages: {}\nstyle: {}\nslideshow: show.qml\n"
s = re.sub(r"(?m)^componentName:.*", "componentName: fyahos", s)
rep = {"productName": "FyahOS", "shortProductName": "FyahOS", "version": "1.0", "shortVersion": "1.0",
       "versionedName": "FyahOS 1.0", "shortVersionedName": "FyahOS 1.0", "bootloaderEntryName": "FyahOS"}
for k, v in rep.items():
    if re.search(rf"(?m)^\s+{k}:", s):
        s = re.sub(rf"(?m)^(\s+){k}:.*", rf"\g<1>{k}: {v}", s)
for k, v in {"productLogo": "logo.png", "productIcon": "icon.png", "productWelcome": "welcome.png"}.items():
    s = re.sub(rf"(?m)^(\s+){k}:.*", rf'\g<1>{k}: "{v}"', s)
s = re.sub(r"(?m)^(\s+)sidebarBackground:.*", r'\1sidebarBackground: "#120C0C"', s)
s = re.sub(r"(?m)^(\s+)sidebarTextHighlight:.*", r'\1sidebarTextHighlight: "#E2521F"', s)
s = re.sub(r"(?m)^(\s+)sidebarSelect:.*", r'\1sidebarSelect: "#E2521F"', s)
open(p, "w").write(s)
EOF
  sed -i -E 's/^branding:.*/branding: fyahos/' /etc/calamares/settings.conf 2>/dev/null || true
  # FyahOS instalado ocupa ~25 GB (Steam, Wine, Flatpak): el instalador avisa si el disco es menor de 40 GB
  W=/etc/calamares/modules/welcome.conf
  if [[ -f "$W" ]]; then
    sed -i -E 's/^(\s*requiredStorage:).*/\1 40.0/; s/^(\s*requiredRam:).*/\1 3.5/' "$W"
    grep -q '^\s*requiredStorage:' "$W" || echo "requiredStorage: 40.0" >> "$W"
  fi
fi
echo "Tema FyahOS instalado."
