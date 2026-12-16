"""Detección de hardware sin dependencias externas (solo /proc, /sys y utilidades estándar)."""
from __future__ import annotations

import glob
import json
import os
import re
import shutil
import subprocess
from dataclasses import asdict, dataclass, field


def _read(path: str, default: str = "") -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return default


def _run(cmd: list[str], timeout: float = 5) -> str:
    if not shutil.which(cmd[0]):
        return ""
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


@dataclass
class CPU:
    model: str = "Desconocida"
    vendor: str = ""
    cores: int = 0
    threads: int = 0
    max_mhz: int = 0
    x86_level: int = 1          # nivel de microarquitectura x86-64 (v1..v4)
    scaling_driver: str = ""    # intel_pstate, amd-pstate-epp, acpi-cpufreq...
    hybrid: bool = False        # núcleos P/E (Intel 12.ª gen o superior)


@dataclass
class GPU:
    name: str = "Desconocida"
    vendor: str = ""            # nvidia / amd / intel
    driver: str = ""            # nvidia, amdgpu, i915, xe, nouveau, radeon
    vram_mb: int = 0
    integrated: bool = False
    pci_id: str = ""


@dataclass
class Disk:
    name: str
    kind: str                   # nvme / ssd / hdd
    size_gb: int
    is_root: bool = False


@dataclass
class Display:
    width: int = 1920
    height: int = 1080
    refresh: int = 60


@dataclass
class Hardware:
    cpu: CPU = field(default_factory=CPU)
    gpus: list[GPU] = field(default_factory=list)
    ram_mb: int = 0
    disks: list[Disk] = field(default_factory=list)
    display: Display = field(default_factory=Display)
    laptop: bool = False
    kernel: str = ""
    vm: bool = False
    vulkan: bool = True         # la GPU soporta Vulkan (necesario para DXVK/Proton)

    @property
    def is_old(self) -> bool:
        """Equipo antiguo o modesto: se activa el perfil Ligero automáticamente."""
        c = self.cpu
        weak_cpu = c.threads <= 2 or (c.threads <= 4 and c.x86_level <= 2)
        rd = self.root_disk
        return bool((self.ram_mb and self.ram_mb <= 4600) or weak_cpu or not self.vulkan
                    or (rd is not None and rd.kind == "hdd" and self.ram_mb <= 8600))

    @property
    def main_gpu(self) -> GPU:
        dedicated = [g for g in self.gpus if not g.integrated]
        pool = dedicated or self.gpus or [GPU()]
        return max(pool, key=lambda g: g.vram_mb)

    @property
    def root_disk(self) -> Disk | None:
        return next((d for d in self.disks if d.is_root), self.disks[0] if self.disks else None)

    def to_dict(self) -> dict:
        return asdict(self)


# ---------------------------------------------------------------- CPU
def detect_cpu() -> CPU:
    cpu = CPU()
    info = _read("/proc/cpuinfo")
    m = re.search(r"model name\s*:\s*(.+)", info)
    if m:
        cpu.model = re.sub(r"\s+", " ", m.group(1)).replace("(R)", "").replace("(TM)", "").strip()
    m = re.search(r"vendor_id\s*:\s*(\S+)", info)
    if m:
        cpu.vendor = {"GenuineIntel": "intel", "AuthenticAMD": "amd"}.get(m.group(1), m.group(1).lower())
    cpu.threads = os.cpu_count() or 1
    core_ids = set(re.findall(r"physical id\s*:\s*(\d+)[\s\S]*?core id\s*:\s*(\d+)", info))
    cpu.cores = len(core_ids) or cpu.threads

    flags_m = re.search(r"^flags\s*:\s*(.+)$", info, re.M)
    flags = set(flags_m.group(1).split()) if flags_m else set()
    v2 = {"cx16", "lahf_lm", "popcnt", "sse4_1", "sse4_2", "ssse3"}
    v3 = {"avx", "avx2", "bmi1", "bmi2", "f16c", "fma", "abm", "movbe", "xsave"}
    v4 = {"avx512f", "avx512bw", "avx512cd", "avx512dq", "avx512vl"}
    cpu.x86_level = 4 if (v2 | v3 | v4) <= flags else 3 if (v2 | v3) <= flags else 2 if v2 <= flags else 1
    cpu.hybrid = "hybrid" in flags or os.path.exists("/sys/devices/cpu_atom")

    freqs = [int(_read(p, "0") or 0) for p in glob.glob("/sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq")]
    if freqs and max(freqs):
        cpu.max_mhz = max(freqs) // 1000
    else:
        m = re.search(r"cpu MHz\s*:\s*([\d.]+)", info)
        cpu.max_mhz = int(float(m.group(1))) if m else 0
    cpu.scaling_driver = _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver")
    return cpu


# ---------------------------------------------------------------- GPU
_VENDORS = {"0x10de": "nvidia", "0x1002": "amd", "0x8086": "intel"}


def _lspci_names() -> dict[str, str]:
    """Devuelve {slot_pci: nombre comercial} usando lspci si existe."""
    names = {}
    for line in _run(["lspci", "-mm", "-D"]).splitlines():
        parts = re.findall(r'"([^"]*)"', line)
        slot = line.split(" ", 1)[0]
        if len(parts) >= 3 and re.search(r"VGA|3D|Display", parts[0]):
            dev = parts[2]
            br = re.search(r"\[([^\]]+)\]", dev)  # p.ej. "AD104 [GeForce RTX 4070]"
            names[slot] = f"{parts[1].split(' ')[0]} {br.group(1) if br else dev}"
    return names


def detect_gpus() -> list[GPU]:
    gpus: list[GPU] = []
    names = _lspci_names()
    seen = set()
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        if "-" in os.path.basename(card):
            continue  # salidas de vídeo (card0-HDMI-A-1), no tarjetas
        dev = os.path.realpath(os.path.join(card, "device"))
        slot = os.path.basename(dev)
        if slot in seen:
            continue
        seen.add(slot)
        g = GPU(pci_id=slot)
        g.vendor = _VENDORS.get(_read(os.path.join(dev, "vendor")), "otro")
        drv = os.path.join(dev, "driver")
        g.driver = os.path.basename(os.path.realpath(drv)) if os.path.exists(drv) else ""
        g.name = names.get(slot, f"GPU {g.vendor.upper()}")
        vram = _read(os.path.join(dev, "mem_info_vram_total"), "0")
        g.vram_mb = int(vram) // (1024 * 1024) if vram.isdigit() else 0
        # Bus PCI 00:xx = integrada en la placa/CPU en casi todos los equipos
        g.integrated = (g.vendor == "intel" and "Arc" not in g.name) or slot.startswith("0000:00:")
        if g.vendor == "amd" and g.vram_mb and g.vram_mb <= 2048 and "RX" not in g.name:
            g.integrated = True  # APU Ryzen: VRAM reservada pequeña
        gpus.append(g)

    smi = _run(["nvidia-smi", "--query-gpu=name,memory.total,pci.bus_id", "--format=csv,noheader,nounits"])
    for line in smi.splitlines():
        try:
            name, mem, bus = [x.strip() for x in line.split(",")]
        except ValueError:
            continue
        bus = bus.lower()
        for g in gpus:
            if g.vendor == "nvidia" and g.pci_id.endswith(bus[-7:]):
                g.name, g.vram_mb = name, int(float(mem))
    for g in gpus:
        if g.vendor == "nvidia" and not g.vram_mb:
            g.vram_mb = _guess_nvidia_vram(g.name)
    return gpus


def _guess_nvidia_vram(name: str) -> int:
    """Sin driver propietario no hay forma fiable de leer la VRAM: estimación por modelo."""
    table = [(r"(4090|5090)", 24576), (r"(4080|5080|3090)", 16384), (r"(4070 Ti S|5070 Ti|4060 Ti 16)", 16384),
             (r"(4070|5070|3080|3060\b)", 12288), (r"(4060|3070|3060 Ti|2080|2070|5060)", 8192),
             (r"(2060|1660|1060)", 6144), (r"(1650|1050)", 4096)]
    for pat, mb in table:
        if re.search(pat, name):
            return mb
    return 0


# Sin Vulkan 1.3 usable: Intel hasta Haswell (HD 2000-5000, Iris 5100/5200), GeForce antiguas, Radeon HD 2000-6000
_OLD_GPU = re.compile(r"(GMA|\bHD Graphics(?: (?:[234]\d00|5000))?(?! \d)|Iris(?: Pro)? (?:Graphics )?5[12]00|Haswell|Ivy ?Bridge|Ironlake|Sandy|"
                      r"GeForce (8|9|[2-7]\d\d) |Radeon HD [2-6]\d{3}|Radeon X|Mobility Radeon)", re.I)


def detect_vulkan(gpus: list[GPU]) -> bool:
    """True si hay una GPU con Vulkan 1.3 o superior: es lo que exige DXVK 2.x/VKD3D (Proton).

    Con Vulkan 1.2 o menos (p. ej. Intel Haswell/HD 4400, driver hasvk) los juegos de Windows
    se cierran al arrancar con DXVK, así que se usa WineD3D (OpenGL).
    """
    out = _run(["vulkaninfo", "--summary"], timeout=10)
    if out:
        ok = False
        for block in re.split(r"\n(?=GPU\d+:)", out):
            t = re.search(r"deviceType\s*=\s*PHYSICAL_DEVICE_TYPE_(\w+)", block)
            v = re.search(r"apiVersion\s*=\s*(\d+)\.(\d+)", block)
            if t and t.group(1) != "CPU" and v and (int(v.group(1)), int(v.group(2))) >= (1, 3):
                ok = True
        return ok
    if not gpus:
        return False
    return any(g.driver not in ("radeon",) and not _OLD_GPU.search(g.name) for g in gpus)


# ---------------------------------------------------------------- RAM / discos / pantalla
def detect_ram_mb() -> int:
    m = re.search(r"MemTotal:\s+(\d+)", _read("/proc/meminfo"))
    return int(m.group(1)) // 1024 if m else 0


def detect_disks() -> list[Disk]:
    root_src = ""
    for line in _read("/proc/mounts").splitlines():
        p = line.split()
        if len(p) > 1 and p[1] == "/":
            root_src = p[0]
    disks = []
    for blk in sorted(glob.glob("/sys/block/*")):
        name = os.path.basename(blk)
        if re.match(r"(loop|ram|zram|dm-|sr|md)", name):
            continue
        sectors = _read(os.path.join(blk, "size"), "0")
        size_gb = int(sectors) * 512 // 10**9 if sectors.isdigit() else 0
        if size_gb == 0:
            continue
        rot = _read(os.path.join(blk, "queue/rotational"), "0") == "1"
        kind = "nvme" if name.startswith("nvme") else "hdd" if rot else "ssd"
        disks.append(Disk(name=name, kind=kind, size_gb=size_gb, is_root=bool(root_src) and name in root_src))
    return disks


def detect_display() -> Display:
    d = Display()
    out = _run(["kscreen-doctor", "-j"])
    if out:
        try:
            for o in json.loads(out).get("outputs", []):
                if o.get("enabled") and o.get("connected"):
                    mode = next((m for m in o.get("modes", []) if m.get("id") == o.get("currentModeId")), None)
                    if mode:
                        d.width, d.height = mode["size"]["width"], mode["size"]["height"]
                        d.refresh = round(mode["refreshRate"])
                        return d
        except (ValueError, KeyError, TypeError):
            pass
    out = _run(["xrandr", "--current"])
    m = re.search(r"^\s+(\d+)x(\d+)\s+.*?([\d.]+)\*", out, re.M)
    if m:
        d.width, d.height, d.refresh = int(m.group(1)), int(m.group(2)), round(float(m.group(3)))
        return d
    # Sin sesión gráfica (servicio de primer arranque): modo preferido por EDID de DRM
    for modes in glob.glob("/sys/class/drm/card*-*/modes"):
        if _read(os.path.join(os.path.dirname(modes), "status")) == "connected":
            first = _read(modes).splitlines()
            if first:
                w, h = first[0].split("x")
                d.width, d.height = int(w), int(re.sub(r"\D.*", "", h))
                break
    return d


def scan() -> Hardware:
    gpus = detect_gpus()
    return Hardware(
        cpu=detect_cpu(),
        gpus=gpus,
        vulkan=detect_vulkan(gpus),
        ram_mb=detect_ram_mb(),
        disks=detect_disks(),
        display=detect_display(),
        laptop=bool(glob.glob("/sys/class/power_supply/BAT*")),
        kernel=os.uname().release,
        vm=_read("/sys/class/dmi/id/sys_vendor") in ("QEMU", "VMware, Inc.", "innotek GmbH", "Microsoft Corporation")
        or "hypervisor" in _read("/proc/cpuinfo"),
    )
