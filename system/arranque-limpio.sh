#!/usr/bin/env bash
# FyahOS — arranque limpio: sin menú de GRUB ni cuenta atrás, directamente el logo de FyahOS.
# También si hay otro sistema instalado (p. ej. Windows): el menú queda oculto igualmente.
#   · Para ver el menú una vez: pulsa Esc (o mantén Mayús izq.) justo al encender.
#   · Para elegir Windows: menú de arranque del fabricante (HP: F9, Dell: F12, Lenovo: F12…).
#   · Para volver a ver siempre el menú: sudo touch /etc/fyahos/menu-arranque && sudo update-grub
# Lo usan customize.sh (ISO) y actualizar.sh (sistemas instalados). Idempotente.
set -u
install -d /etc/default/grub.d /etc/grub.d
cat > /etc/default/grub.d/85-fyahos-arranque-limpio.cfg <<'CFG'
# FyahOS: arranque directo, sin menú ni cuenta atrás
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=0
GRUB_RECORDFAIL_TIMEOUT=0
GRUB_HIDDEN_TIMEOUT_QUIET=true
CFG
# Sin mensajes de texto si el Optimizer aún no ha escrito sus parámetros del núcleo
[[ -f /etc/default/grub.d/90-fyahos.cfg ]] || \
  echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0"' \
  > /etc/default/grub.d/86-fyahos-silencioso.cfg
# Va el último: anula el menú de 10 s que Ubuntu fuerza cuando detecta Windows u otro sistema,
# y el que aparece tras un apagado forzado (recordfail)
cat > /etc/grub.d/42_fyahos_limpio <<'SCRIPT'
#!/bin/sh
[ -e /etc/fyahos/menu-arranque ] && exit 0
echo '# FyahOS: arranque limpio (Esc al encender muestra el menú)'
echo 'set timeout_style=hidden'
echo 'set timeout=0'
SCRIPT
chmod 755 /etc/grub.d/42_fyahos_limpio
# Quita la marca de "arranque fallido" que deja un apagado forzado
[[ -f /boot/grub/grubenv ]] && grub-editenv /boot/grub/grubenv unset recordfail 2>/dev/null
if [[ -z "${FYAHOS_SIN_UPDATE_GRUB:-}" ]] && command -v update-grub >/dev/null && [[ -d /boot/grub ]]; then
  update-grub >/dev/null 2>&1 && echo "  Menú de arranque oculto." || echo "  (update-grub falló)"
fi
exit 0
