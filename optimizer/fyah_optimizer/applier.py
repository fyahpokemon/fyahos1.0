"""Aplica los ajustes al sistema. Se ejecuta como root (vía pkexec o el servicio de primer arranque).

Solo acepta valores de una lista blanca: la interfaz nunca puede pasar comandos arbitrarios.
"""
from __future__ import annotations

import glob
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

from . import STATE_DIR

ALLOWED = {
    "cpu_profile": r"performance|balanced|power-saver",
    "gamemode": r"on|off",
    "split_lock": r"off|default",
    "kernel": r"generic|xanmod-x64v[123]",
    "zram": r"0|25|50|100",
    "max_map_count": r"2147483642|65530",
    "io_scheduler": r"none|mq-deadline|bfq|kyber",
    "gpu_driver": r"nvidia-propietario|mesa-actualizado|sin-cambios",
    "dx_backend": r"vulkan|opengl",
    "shader_cache": r"4|10|20",
    "desktop_effects": r"full|reduced|off",
    "indexer": r"on|off",
    "fps_limit": r"0|[1-9]\d{1,2}",
    "overlay": r"on|off",
    "upscaling": r"on|off",
    "network": r"bbr|cubic",
    "mitigations": r"on|off",
    "render_scale": r"100|85|77|67|58|50",
}

SYSCTL = Path("/etc/sysctl.d/90-fyahos.conf")
ZRAM = Path("/etc/systemd/zram-generator.conf")
UDEV = Path("/etc/udev/rules.d/60-fyahos-ioscheduler.rules")
ENVD = Path("/etc/environment.d/90-fyahos-gaming.conf")
MANGO = Path("/etc/xdg/MangoHud/MangoHud.conf")
GAMEMODE = Path("/etc/gamemode.ini")
GRUB_D = Path("/etc/default/grub.d/90-fyahos.cfg")
PPD_DEFAULT = Path("/etc/fyahos/cpu-profile")
LAUNCH = Path("/etc/fyahos/launch-options")
DESKTOP = Path("/etc/fyahos/desktop-profile")
GAMEPROF = Path("/etc/fyahos/game-profile")     # lo lee el lanzador fyah-juego
NTSYNC = Path("/etc/modules-load.d/fyahos-ntsync.conf")   # lo lee fyah-session-tweaks al iniciar sesión


class ApplyError(Exception):
    pass


def validate(values: dict[str, str]) -> dict[str, str]:
    clean = {}
    for k, v in values.items():
        pat = ALLOWED.get(k)
        if pat is None:
            raise ApplyError(f"Ajuste desconocido: {k}")
        if not re.fullmatch(pat, str(v)):
            raise ApplyError(f"Valor no permitido para {k}: {v}")
        clean[k] = str(v)
    return clean


def _write(path: Path, content: str, log: list[str]):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_text() == content:
        return
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(content)
    os.replace(tmp, path)
    log.append(f"Escrito {path}")


def _run(cmd: list[str], log: list[str], check: bool = False) -> bool:
    if not shutil.which(cmd[0]):
        log.append(f"(omitido, no instalado) {' '.join(cmd)}")
        return False
    r = subprocess.run(cmd, capture_output=True, text=True)
    log.append(f"$ {' '.join(cmd)} -> {r.returncode}")
    if r.returncode and check:
        raise ApplyError(r.stderr.strip() or f"Falló {' '.join(cmd)}")
    return r.returncode == 0


def apply(values: dict[str, str], launch_options: str = "", root: str = "/", dry_run: bool = False,
          boot: bool = False, display: tuple[int, int, int] = (1920, 1080, 60)) -> list[str]:
    """Aplica los ajustes. Con root distinto de "/" escribe en esa carpeta (para pruebas y la ISO).

    boot=True (servicio de primer arranque): solo escribe configuración y no instala paquetes ni
    espera a otros servicios, para no retrasar nunca la pantalla de inicio de sesión.
    """
    v = validate(values)
    log: list[str] = []
    R = lambda p: Path(root) / p.relative_to("/")  # noqa: E731
    live = root == "/" and not dry_run
    restart_needed = False

    # sysctl
    sysctl = ["# Generado por FyahOS Optimizer", f"vm.max_map_count = {v.get('max_map_count', '2147483642')}"]
    if v.get("zram", "50") != "0":
        sysctl += ["vm.swappiness = 180", "vm.page-cluster = 0", "vm.watermark_boost_factor = 0",
                   "vm.watermark_scale_factor = 125"]
    else:
        sysctl += ["vm.swappiness = 10"]
    sysctl += ["vm.dirty_background_bytes = 134217728", "vm.dirty_bytes = 536870912",
               "kernel.sched_autogroup_enabled = 1", "kernel.nmi_watchdog = 0",
               # sin compactación proactiva de memoria ni esperas por bloqueos de página: evita micro-tirones
               "vm.compaction_proactiveness = 0", "vm.page_lock_unfairness = 1"]
    if v.get("split_lock") == "off":
        sysctl.append("kernel.split_lock_mitigate = 0")
    if v.get("network", "bbr") == "bbr":
        sysctl += ["net.core.default_qdisc = fq", "net.ipv4.tcp_congestion_control = bbr"]
    else:
        sysctl += ["net.core.default_qdisc = fq_codel", "net.ipv4.tcp_congestion_control = cubic"]
    _write(R(SYSCTL), "\n".join(sysctl) + "\n", log)

    # zram
    if "zram" in v:
        if v["zram"] == "0":
            _write(R(ZRAM), "# zram desactivado por FyahOS Optimizer\n", log)
        else:
            _write(R(ZRAM), f"[zram0]\nzram-size = ram * {int(v['zram']) / 100:g}\n"
                            "compression-algorithm = zstd\nswap-priority = 100\nfs-type = swap\n", log)

    # planificador de E/S por tipo de disco
    if "io_scheduler" in v:
        s = v["io_scheduler"]
        nvme = s if s in ("none", "kyber") else "none"
        ssd = s if s in ("mq-deadline", "kyber", "bfq") else "mq-deadline"
        _write(R(UDEV), "# Generado por FyahOS Optimizer\n"
               f'ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{{queue/scheduler}}="{nvme}"\n'
               f'ACTION=="add|change", KERNEL=="sd[a-z]*|mmcblk[0-9]*", ATTR{{queue/rotational}}=="0", ATTR{{queue/scheduler}}="{ssd}"\n'
               'ACTION=="add|change", KERNEL=="sd[a-z]*", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"\n', log)
        if live:
            for q in glob.glob("/sys/block/*/queue/scheduler"):
                dev = q.split("/")[3]
                want = nvme if dev.startswith("nvme") else ssd
                try:
                    Path(q).write_text(want)
                except OSError:
                    pass

    # perfil de energía de la CPU (power-profiles-daemon)
    if "cpu_profile" in v:
        _write(R(PPD_DEFAULT), v["cpu_profile"] + "\n", log)
        if live and not boot:  # en el arranque lo hace fyahos-cpu-profile.service
            _run(["timeout", "10", "powerprofilesctl", "set", v["cpu_profile"]], log)

    # GameMode
    if "gamemode" in v:
        _write(R(GAMEMODE), "; Generado por FyahOS Optimizer\n[general]\nrenice=10\nioprio=0\nsoftrealtime=auto\n"
               "inhibit_screensaver=1\n\n[gpu]\napply_gpu_optimisations=accept-responsibility\ngpu_device=0\n"
               "amd_performance_level=high\nnv_powermizer_mode=1\n\n[custom]\n"
               "start=notify-send -i fyahos 'FyahOS' 'Modo juego activado'\n"
               "end=notify-send -i fyahos 'FyahOS' 'Modo juego desactivado'\n", log)

    # variables de entorno para juegos
    cache_gb = v.get("shader_cache", "10")
    env = ["# Generado por FyahOS Optimizer",
           f"MESA_SHADER_CACHE_MAX_SIZE={cache_gb}G",
           f"__GL_SHADER_DISK_CACHE_SIZE={int(cache_gb) * 1024**3}",
           "__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1",
           "PROTON_ENABLE_NVAPI=1", "DXVK_ENABLE_NVAPI=1",
           "WINE_FULLSCREEN_FSR=1" if v.get("upscaling") == "on" else "WINE_FULLSCREEN_FSR=0",
           "MANGOHUD=1"]
    if v.get("dx_backend") == "opengl":
        env += ["PROTON_USE_WINED3D=1", "FYAHOS_NO_VULKAN=1"]
    _write(R(ENVD), "\n".join(env) + "\n", log)

    # MangoHud
    fps = v.get("fps_limit", "0")
    _write(R(MANGO), "# Generado por FyahOS Optimizer\n"
           f"{'no_display' if v.get('overlay', 'off') == 'off' else '# visible'}\n"
           f"fps_limit={fps}\nfps_limit_method=early\ntoggle_hud=Shift_R+F12\ntoggle_fps_limit=Shift_L+F1\n"
           "position=top-left\ncpu_temp\ngpu_temp\nram\nvram\nframetime\nbackground_alpha=0.4\n"
           "text_color=FFFFFF\ngpu_color=E2621F\ncpu_color=F7943A\n", log)

    if "desktop_effects" in v or "indexer" in v:
        _write(R(DESKTOP), f"effects={v.get('desktop_effects', 'full')}\nindexer={v.get('indexer', 'off')}\n", log)

    # perfil del lanzador fyah-juego
    w, h, hz = (int(x) for x in display)
    _write(R(GAMEPROF), "# Generado por FyahOS Optimizer (lo usa fyah-juego)\n"
           f"escala={v.get('render_scale', '100')}\nfps={v.get('fps_limit', '0')}\n"
           f"ancho={w}\nalto={h}\nhz={hz}\ndx={v.get('dx_backend', 'vulkan')}\nnitidez=2\n", log)
    _write(R(NTSYNC), "# NTSYNC: sincronización de Windows en el núcleo (Wine/Proton más rápidos)\nntsync\n", log)
    if live:
        _run(["modprobe", "ntsync"], log)

    if launch_options:
        _write(R(LAUNCH), launch_options + "\n", log)

    # parámetros del núcleo
    if "mitigations" in v or "split_lock" in v or "gpu_driver" in v:
        # arranque silencioso: solo el logo de FyahOS, sin mensajes de texto ni cursor parpadeando
        params = ["quiet", "splash", "loglevel=3", "rd.udev.log_level=3", "vt.global_cursor_default=0", "nowatchdog"]
        if v.get("mitigations") == "off":
            params.append("mitigations=off")
        if v.get("split_lock") == "off":
            params.append("split_lock_detect=off")
        if v.get("gpu_driver") == "nvidia-propietario":
            params.append("nvidia-drm.modeset=1 nvidia-drm.fbdev=1")
        _write(R(GRUB_D), f'GRUB_CMDLINE_LINUX_DEFAULT="{" ".join(params)}"\n', log)
        if live and not boot:
            restart_needed |= _run(["update-grub"], log)

    # paquetes (solo en el sistema real con red y con el usuario delante)
    if live and boot:
        nb = ["--no-block"]
        _run(["sysctl", "--system"], log)
        _run(["udevadm", "trigger", "--subsystem-match=block"], log)
        # zram: la nueva configuración se aplica en el siguiente arranque (reiniciarlo en uso falla)
        if v.get("gpu_driver", "sin-cambios") != "sin-cambios" or v.get("kernel", "generic") != "generic":
            log.append("PENDIENTE: driver gráfico y núcleo se instalarán al pulsar «Aplicar ajustes» en FyahOS Optimizer.")
    elif live:
        pkgs: list[str] = []
        if v.get("gpu_driver") == "nvidia-propietario":
            if not _run(["ubuntu-drivers", "install", "--gpgpu"], log):
                log.append("No se pudo instalar el driver NVIDIA (¿sin conexión?). Se reintentará en el próximo arranque.")
            restart_needed = True
        elif v.get("gpu_driver") == "mesa-actualizado":
            if _run(["add-apt-repository", "-y", "ppa:kisak/kisak-mesa"], log):
                pkgs += ["mesa-vulkan-drivers", "mesa-vulkan-drivers:i386", "libgl1-mesa-dri:i386"]
        if v.get("kernel", "generic").startswith("xanmod"):
            pkgs.append("linux-" + v["kernel"])
            restart_needed = True
        if pkgs:
            _run(["apt-get", "update", "-q"], log)
            _run(["env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", "-q", *pkgs], log)
        _run(["sysctl", "--system"], log)
        _run(["udevadm", "trigger", "--subsystem-match=block"], log)
        _run(["systemctl", "daemon-reload"], log)
        _run(["systemctl", "--no-block", "restart", "systemd-zram-setup@zram0.service"], log)

    if restart_needed:
        log.append("REINICIO_NECESARIO")
    return log


def save_state(hw: dict, plan: dict, values: dict, log: list[str], root: str = "/"):
    d = Path(root) / STATE_DIR.lstrip("/")
    d.mkdir(parents=True, exist_ok=True)
    (d / "state.json").write_text(json.dumps(
        {"timestamp": int(time.time()), "hardware": hw, "plan": plan, "applied": values, "log": log},
        indent=2, ensure_ascii=False))
