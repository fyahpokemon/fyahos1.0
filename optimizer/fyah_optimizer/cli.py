"""Puntos de entrada.

fyah-optimizer                 abre la interfaz gráfica
fyah-optimizer --first-run     muestra el informe del primer arranque (autostart)
fyah-optimizer scan            imprime el hardware detectado (JSON)
fyah-optimizer plan [perfil]   imprime los ajustes recomendados (JSON)
fyah-optimizer-helper auto     (root) escanea y aplica el perfil recomendado (Equilibrado o Ligero) — primer arranque
fyah-optimizer-helper apply F  (root) aplica los ajustes de un JSON {"values":{...},"launch_options":"..."}
"""
from __future__ import annotations

import argparse
import json
import os
import sys

from . import hardware
from .advisor import PROFILES, build_plan, default_profile


def main(argv=None):
    p = argparse.ArgumentParser(prog="fyah-optimizer")
    p.add_argument("cmd", nargs="?", default="gui", choices=["gui", "scan", "plan"])
    p.add_argument("profile", nargs="?", default=None, choices=list(PROFILES))
    p.add_argument("--first-run", action="store_true")
    a = p.parse_args(argv)
    if a.cmd == "scan":
        print(json.dumps(hardware.scan().to_dict(), indent=2, ensure_ascii=False))
    elif a.cmd == "plan":
        hw = hardware.scan()
        print(json.dumps(build_plan(hw, a.profile or default_profile(hw)).to_dict(), indent=2, ensure_ascii=False))
    else:
        from .gui import run
        sys.exit(run(first_run=a.first_run))


def helper(argv=None):
    from .applier import ApplyError, apply, save_state
    p = argparse.ArgumentParser(prog="fyah-optimizer-helper")
    p.add_argument("cmd", choices=["auto", "apply"])
    p.add_argument("file", nargs="?")
    p.add_argument("--root", default="/")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--boot", action="store_true", help="primer arranque: sin instalar paquetes")
    a = p.parse_args(argv)
    if os.geteuid() != 0 and a.root == "/" and not a.dry_run:
        sys.exit("Este comando necesita permisos de administrador.")
    hw = hardware.scan()
    try:
        if a.cmd == "auto":
            plan = build_plan(hw, default_profile(hw))
            values, launch = plan.values(), plan.launch_options
        else:
            with open(a.file, encoding="utf-8") as f:
                req = json.load(f)
            values, launch = req["values"], req.get("launch_options", "")
            plan = build_plan(hw, req.get("profile", "equilibrado"))
        d = hw.display
        log = apply(values, launch, root=a.root, dry_run=a.dry_run, boot=a.boot,
                    display=(d.width, d.height, d.refresh))
        save_state(hw.to_dict(), plan.to_dict(), values, log, root=a.root)
    except (ApplyError, OSError, KeyError, ValueError) as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
    print("\n".join(log))


if __name__ == "__main__":
    main()
