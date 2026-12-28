#!/usr/bin/env bash
# FyahOS — Bluetooth compatible con todo tipo de dispositivos (teclados, ratones, mandos,
# auriculares, altavoces) de Bluetooth clásico y Bluetooth LE 4.0-5.4.
# Lo usan customize.sh (al crear la ISO) y actualizar.sh (en sistemas instalados). Idempotente.
set -u
pon() {  # pon ARCHIVO SECCIÓN CLAVE VALOR: fija la clave (aunque esté comentada) dentro de su sección
  python3 - "$@" <<'PY'
import re, sys
from pathlib import Path
f, sec, key, val = sys.argv[1:5]
p = Path(f)
lines = p.read_text().splitlines() if p.exists() else []
out, cur, done, found_sec = [], None, False, False
pat = re.compile(r"^\s*#?\s*" + re.escape(key) + r"\s*=")
for l in lines:
    m = re.match(r"^\s*\[(.+)\]\s*$", l)
    if m:
        if cur == sec and not done:
            out.append(f"{key} = {val}"); done = True
        cur = m.group(1); found_sec |= cur == sec
    elif cur == sec and not done and pat.match(l):
        out.append(f"{key} = {val}"); done = True; continue
    out.append(l)
if not done:
    if cur != sec:
        if not found_sec:
            out += ["", f"[{sec}]"]
        else:  # la sección existe antes: añadir justo tras su cabecera
            i = next(i for i, l in enumerate(out) if l.strip() == f"[{sec}]")
            out.insert(i + 1, f"{key} = {val}"); done = True
    if not done:
        out.append(f"{key} = {val}")
p.parent.mkdir(parents=True, exist_ok=True)
p.write_text("\n".join(out) + "\n")
PY
}
M=/etc/bluetooth/main.conf; I=/etc/bluetooth/input.conf
pon $M General ControllerMode dual            # Bluetooth clásico y LE a la vez
pon $M General FastConnectable true           # reconexión rápida de teclados/auriculares
pon $M General JustWorksRepairing always      # re-emparejar sin errores si el dispositivo olvidó la clave
pon $M General Experimental true              # nivel de batería de los dispositivos y funciones LE recientes
pon $M General KernelExperimental true
pon $M Policy AutoEnable true                 # Bluetooth encendido al arrancar
pon $M Policy ReconnectAttempts 7
pon $M Policy ReconnectIntervals 1,2,4,8,16,32,64
pon $I General ClassicBondedOnly false        # teclados y mandos baratos que no completan el "bonding"
pon $I General UserspaceHID true              # HID por uhid: compatible con teclados BLE (HOGP)
pon $I General IdleTimeout 0                  # no desconectar teclados por inactividad
modprobe uhid 2>/dev/null || true
systemctl enable bluetooth.service >/dev/null 2>&1 || true
command -v rfkill >/dev/null && rfkill unblock bluetooth 2>/dev/null || true
exit 0
