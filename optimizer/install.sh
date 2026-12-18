#!/usr/bin/env bash
# Instala FyahOS Optimizer en un sistema (o en un chroot con DESTDIR=/ruta).
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
D="${DESTDIR:-}"
install -d "$D/usr/lib/fyahos" "$D/usr/bin" "$D/usr/share/applications" "$D/etc/xdg/autostart" \
           "$D/usr/share/polkit-1/actions" "$D/usr/lib/systemd/system"
rm -rf "$D/usr/lib/fyahos/fyah_optimizer"
cp -r "$src/fyah_optimizer" "$D/usr/lib/fyahos/"
find "$D/usr/lib/fyahos" -name '__pycache__' -prune -exec rm -rf {} +
install -m755 "$src/bin/fyah-optimizer" "$src/bin/fyah-optimizer-helper" "$src/bin/fyah-session-tweaks" "$src/bin/fyah-juego" "$src/bin/fyah-hud" "$src/bin/fyah-analizar" "$src/bin/fyah-steam-opciones" "$D/usr/bin/"
install -m644 "$src/data/fyah-optimizer.desktop" "$src/data/fyahos-hud.desktop" "$D/usr/share/applications/"
install -m644 "$src/data/fyah-optimizer-firstrun.desktop" "$src/data/fyahos-session-tweaks.desktop" "$D/etc/xdg/autostart/"
install -m644 "$src/data/org.fyahos.optimizer.policy" "$D/usr/share/polkit-1/actions/"
install -m644 "$src/data/fyahos-firstboot.service" "$src/data/fyahos-cpu-profile.service" "$D/usr/lib/systemd/system/"
echo "FyahOS Optimizer instalado."
