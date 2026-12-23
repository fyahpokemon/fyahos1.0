"""Convierte el hardware detectado en ajustes recomendados.

Cada ajuste lleva su motivo en lenguaje llano para que el usuario entienda
por qué se eligió y pueda cambiarlo desde la interfaz.
"""
from __future__ import annotations

import re
from dataclasses import asdict, dataclass, field

from .hardware import Hardware

PROFILES = {
    "equilibrado": "Equilibrado — buen rendimiento sin sacrificar calidad (recomendado)",
    "rendimiento": "Rendimiento — máximos FPS, menos calidad gráfica",
    "calidad": "Calidad — máxima calidad gráfica a FPS estables",
    "ligero": "Ligero — para equipos antiguos: escritorio sin efectos y mínimo consumo",
}
TIER_NAMES = {1: "Básico", 2: "Medio", 3: "Alto", 4: "Entusiasta"}
SCALES = [100, 85, 77, 67, 58, 50]
SHIFT = {"rendimiento": -1, "equilibrado": 0, "calidad": 1, "ligero": -1}


@dataclass
class Setting:
    id: str
    group: str
    label: str
    value: str
    options: list[tuple[str, str]]
    reason: str
    restart: bool = False
    advanced: bool = False


@dataclass
class Plan:
    profile: str
    cpu_tier: int
    gpu_tier: int
    overall_tier: int
    game_resolution: str
    game_preset: str
    target_fps: int
    launch_options: str
    settings: list[Setting] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)

    def get(self, sid: str) -> Setting:
        return next(s for s in self.settings if s.id == sid)

    def to_dict(self) -> dict:
        return asdict(self)

    def values(self) -> dict[str, str]:
        return {s.id: s.value for s in self.settings}


# ---------------------------------------------------------------- clasificación
def gpu_tier(hw: Hardware) -> int:
    g = hw.main_gpu
    n = g.name
    if g.integrated:
        # iGPU modernas (Radeon 780M/890M, Arc integrada) aguantan juegos ligeros a 1080p bajo
        return 2 if re.search(r"(7[68]0M|8[89]0M|Arc)", n) else 1
    rules = [
        (r"RTX\s*(40[89]0|50[789]0)|RX\s*(79[05]0|90[67]0)", 4),
        (r"RTX\s*(4070|3080|3090|5060|4060\s*Ti)|RX\s*(78|77|69|68)\d0|RX\s*9060|Arc\s*B5", 3),
        (r"RTX\s*(4060|3070|3060|20[678]0)|RX\s*(67|66|57)\d0|Arc\s*A7", 3),
        (r"RTX\s*3050|GTX\s*(16[56]0|10[78]0)|RX\s*(65|56|55)\d0|RX\s*5[78]0|Arc\s*A[35]", 2),
    ]
    for pat, t in rules:
        if re.search(pat, n, re.I):
            return t
    if g.vram_mb >= 12000:
        return 3
    if g.vram_mb >= 6000:
        return 2
    return 1 if g.vram_mb else 2


def cpu_tier(hw: Hardware) -> int:
    c = hw.cpu
    t = 1
    if c.threads >= 8:
        t = 2
    if c.threads >= 12 and c.x86_level >= 3:
        t = 3
    if c.threads >= 16 and c.x86_level >= 3 and c.max_mhz >= 4500:
        t = 4
    if re.search(r"X3D", c.model):
        t = max(t, 4)
    return t


def default_profile(hw: Hardware) -> str:
    return "ligero" if hw.is_old else "equilibrado"


# ---------------------------------------------------------------- plan
def build_plan(hw: Hardware, profile: str = "equilibrado") -> Plan:
    gt, ct = gpu_tier(hw), cpu_tier(hw)
    overall = min(gt, ct + 1)  # la GPU manda en juegos, pero una CPU floja limita
    ram_gb = max(1, round(hw.ram_mb / 1024))
    disp = hw.display
    g = hw.main_gpu
    notes: list[str] = []

    # --- resolución, calidad y FPS objetivo para los juegos
    shift = SHIFT[profile]
    presets = ["Bajo", "Medio", "Alto", "Ultra"]
    level = max(0, min(3, overall - 1 + shift))
    # Altura de renderizado que la GPU mueve con soltura; si es menor que la nativa se reescala con FSR
    heights = [720, 900, 1080, 1440, 2160]
    idx = {1: 0, 2: 2, 3: 3, 4: 4}[overall] + shift
    comfy_h = heights[max(0, min(len(heights) - 1, idx))]
    upscale = comfy_h < disp.height and disp.height / comfy_h > 1.15
    render_w, render_h = disp.width, disp.height
    if upscale:
        render_h = comfy_h
        render_w = int(disp.width * comfy_h / disp.height) // 2 * 2
    target_fps = disp.refresh
    if overall == 1 and profile != "calidad" and not hw.vulkan:
        # GPU muy antigua (sin Vulkan 1.3): 30 FPS estables se juegan mejor que 40-50 con tirones
        target_fps = min(disp.refresh, 30)
    elif overall == 1:
        # Gráfica integrada moderna (Intel HD 500+, Vega...): 60 FPS como máximo
        target_fps = min(disp.refresh, 60)
    elif overall <= 2 and disp.refresh > 60:
        target_fps = 60 if profile != "rendimiento" else min(disp.refresh, 90)
    elif overall == 3 and disp.refresh > 144 and profile == "calidad":
        target_fps = 144

    # Escala de renderizado para el lanzador fyah-juego (gamescope + FSR)
    scale = round(100 * render_h / disp.height) if disp.height else 100
    scale = min(SCALES, key=lambda x: abs(x - scale))
    if profile == "ligero" or overall == 1:
        scale = min(scale, 58 if hw.vulkan else 50)
    # Todo lo aplica el lanzador de FyahOS según el perfil guardado
    launch = ["fyah-juego %command%"]

    # --- CPU
    if profile == "ligero" and not hw.laptop:
        cpu_val, cpu_reason = "performance", "CPU modesta: siempre a máxima frecuencia para que el escritorio vaya fluido."
    elif hw.laptop:
        cpu_val, cpu_reason = "balanced", "Portátil: modo equilibrado en escritorio; GameMode sube a rendimiento al abrir un juego."
    elif profile == "rendimiento" or ct <= 2:
        cpu_val, cpu_reason = "performance", "Sobremesa: la CPU va siempre a máxima frecuencia para evitar tirones."
    else:
        cpu_val, cpu_reason = "balanced", "CPU potente: en reposo ahorra energía y GameMode la pone a tope al jugar."

    # --- zram (swap comprimido en RAM)
    zram = "100" if ram_gb <= 8 else "50" if ram_gb <= 16 else "25"
    if profile == "ligero":
        zram = "100" if ram_gb <= 8 else "50"
    zram_reason = f"{ram_gb} GB de RAM: swap comprimido del {zram}% para que no haya parones al quedarse sin memoria."

    # --- disco
    rd = hw.root_disk
    sched = {"nvme": "none", "ssd": "mq-deadline", "hdd": "bfq"}.get(rd.kind if rd else "ssd", "mq-deadline")
    sched_reason = {
        "none": "NVMe: sin planificador, el propio disco gestiona la cola (menor latencia).",
        "mq-deadline": "SSD SATA: mq-deadline da la menor latencia al cargar partidas.",
        "bfq": "Disco duro mecánico: BFQ evita que el sistema se congele durante cargas pesadas.",
    }[sched]
    if rd and rd.kind == "hdd":
        notes.append("Tu sistema está en un disco duro mecánico: instalar los juegos en un SSD reducirá mucho los tiempos de carga.")

    # --- núcleo
    kern_val = f"xanmod-x64v{min(3, hw.cpu.x86_level)}" if hw.cpu.x86_level >= 2 and not hw.vm else "generic"
    kern_reason = ("Núcleo XanMod compilado para tu CPU (x86-64-v%d): menor latencia y mejor reparto entre núcleos."
                   % min(3, hw.cpu.x86_level)) if kern_val != "generic" else \
        "Se mantiene el núcleo de Ubuntu (máquina virtual o CPU antigua)."

    # --- GPU
    if g.vendor == "nvidia":
        drv_val = "nvidia-propietario"
        drv_reason = f"{g.name}: el driver propietario de NVIDIA es imprescindible para DLSS, Reflex y buen rendimiento en Vulkan."
    elif g.vendor in ("amd", "intel"):
        drv_val = "mesa-actualizado"
        drv_reason = f"{g.name}: Mesa actualizado mejora la compatibilidad y el rendimiento en juegos recientes de Windows."
    else:
        drv_val, drv_reason = "sin-cambios", "No se reconoce la GPU; se mantiene el driver actual."
    if hw.vm:
        drv_val, drv_reason = "sin-cambios", "Máquina virtual: no se cambian los drivers gráficos."
    if any(x.integrated for x in hw.gpus) and any(not x.integrated for x in hw.gpus):
        notes.append("Tienes gráfica integrada y dedicada: los juegos se lanzan en la dedicada automáticamente.")

    shader_cache = "10" if (rd and rd.size_gb >= 500) else "4"
    if profile == "ligero":
        shader_cache = "4"

    # --- escritorio
    if profile == "ligero":
        fx, fx_reason = "off", "Equipo modesto: sin animaciones ni transparencias, el escritorio responde al instante."
    elif hw.is_old or overall <= 1:
        fx, fx_reason = "reduced", "Efectos reducidos: animaciones más cortas y sin desenfoque para ahorrar GPU."
    else:
        fx, fx_reason = "full", "Tu GPU sobra para los efectos del escritorio: se mantienen completos."
    dx_val = "vulkan" if hw.vulkan else "opengl"
    dx_reason = ("Tu GPU soporta Vulkan: DirectX 9-12 se traduce con DXVK/VKD3D (máximo rendimiento)." if hw.vulkan else
                 "Tu GPU no soporta Vulkan: los juegos de Windows usan WineD3D (OpenGL). Funcionan juegos de "
                 "DirectX 9-11 antiguos, pero no los modernos.")
    if not hw.vulkan:
        notes.append("Tu gráfica no es compatible con Vulkan: Steam/Proton funcionará en modo OpenGL, "
                     "adecuado para juegos de hasta ~2014.")
    if hw.ram_mb and hw.ram_mb <= 4600:
        notes.append("Con 4 GB de RAM o menos, cierra el navegador antes de jugar: ganarás mucha fluidez.")

    if profile == "rendimiento":
        cpu_val = "performance"

    s = [
        Setting("cpu_profile", "Procesador", "Modo de energía de la CPU", cpu_val,
                [("performance", "Rendimiento"), ("balanced", "Equilibrado"), ("power-saver", "Ahorro")], cpu_reason),
        Setting("gamemode", "Procesador", "GameMode al jugar", "on",
                [("on", "Activado"), ("off", "Desactivado")],
                "Al abrir un juego: CPU a tope, prioridad alta al juego y GPU en modo rendimiento."),
        Setting("split_lock", "Procesador", "Penalización split-lock", "off" if hw.cpu.vendor == "intel" else "default",
                [("off", "Desactivada"), ("default", "Por defecto")],
                "Algunos juegos de Windows sufren tirones graves con esta protección en CPUs Intel recientes.", advanced=True),
        Setting("kernel", "Sistema", "Núcleo del sistema", kern_val,
                [(kern_val, kern_val), ("generic", "Ubuntu genérico")] if kern_val != "generic" else [("generic", "Ubuntu genérico")],
                kern_reason, restart=True),
        Setting("zram", "Memoria", "Swap comprimido (zram)", zram,
                [("25", "25%"), ("50", "50%"), ("100", "100%"), ("0", "Desactivado")], zram_reason),
        Setting("max_map_count", "Memoria", "Límite de mapas de memoria", "2147483642",
                [("2147483642", "Alto (como Steam Deck)"), ("65530", "Por defecto")],
                "Necesario para juegos como Counter-Strike 2, Hogwarts Legacy o Star Citizen."),
        Setting("io_scheduler", "Almacenamiento", "Planificador de disco", sched,
                [("none", "Ninguno (NVMe)"), ("mq-deadline", "mq-deadline"), ("bfq", "BFQ"), ("kyber", "Kyber")], sched_reason),
        Setting("gpu_driver", "Gráficos", "Driver gráfico", drv_val,
                [(drv_val, drv_val), ("sin-cambios", "No tocar")] if drv_val != "sin-cambios" else [("sin-cambios", "No tocar")],
                drv_reason, restart=True),
        Setting("dx_backend", "Gráficos", "Traducción de DirectX (Wine/Proton)", dx_val,
                [("vulkan", "Vulkan (DXVK/VKD3D)"), ("opengl", "OpenGL (WineD3D)")], dx_reason),
        Setting("shader_cache", "Gráficos", "Caché de shaders (GB)", shader_cache,
                [("4", "4 GB"), ("10", "10 GB"), ("20", "20 GB")],
                "Una caché grande evita que los juegos vuelvan a compilar shaders (menos tirones)."),
        Setting("desktop_effects", "Escritorio", "Efectos visuales", fx,
                [("full", "Completos"), ("reduced", "Reducidos"), ("off", "Desactivados")], fx_reason),
        Setting("indexer", "Escritorio", "Indexador de archivos (Baloo)", "off",
                [("off", "Desactivado"), ("on", "Activado")],
                "El indexador lee el disco en segundo plano y provoca tirones en juegos y equipos lentos. "
                "Actívalo solo si buscas mucho contenido dentro de documentos."),
        Setting("fps_limit", "Juegos", "Límite de FPS (MangoHud)", str(target_fps),
                [("0", "Sin límite"), ("30", "30"), ("60", "60"), ("90", "90"), ("120", "120"), ("144", "144"),
                 ("165", "165"), ("240", "240"), (str(target_fps), str(target_fps))],
                f"Pantalla a {disp.refresh} Hz: limitar a {target_fps} FPS da una imagen más estable y menos temperatura."),
        Setting("render_scale", "Juegos", "Resolución de renderizado (fyah-juego)", str(scale),
                [("100", "100 % (nativa)"), ("85", "85 %"), ("77", "77 % (FSR Calidad)"), ("67", "67 % (FSR Equilibrado)"),
                 ("58", "58 % (FSR Rendimiento)"), ("50", "50 % (máximo rendimiento)")],
                ("Resolución nativa: tu GPU puede con ella." if scale == 100 else
                 f"Los juegos lanzados con «fyah-juego %command%» se dibujan al {scale} % "
                 f"({disp.width * scale // 100}x{disp.height * scale // 100}) y FSR los reescala a {disp.width}x{disp.height}: "
                 f"la gráfica trabaja unas {round((100 / scale) ** 2, 1)} veces menos.")),
        Setting("overlay", "Juegos", "Contador de FPS en pantalla", "off",
                [("off", "Oculto (Mayús+F12 para mostrar)"), ("on", "Visible")],
                "MangoHud muestra FPS, temperaturas y uso; se alterna con Mayús derecha + F12."),
        Setting("upscaling", "Juegos", "Escalado FSR por defecto", "on" if upscale else "off",
                [("on", "Activado"), ("off", "Desactivado")],
                (f"Tu GPU va justa para {disp.width}x{disp.height}: los juegos se renderizan a {render_w}x{render_h} "
                 "y se reescalan con FSR.") if upscale else "Tu GPU puede con la resolución nativa: no hace falta reescalar."),
        Setting("network", "Red", "Control de congestión TCP", "bbr",
                [("bbr", "BBR (menor latencia)"), ("cubic", "Cubic (por defecto)")],
                "BBR exprime toda la banda ancha (descargas a la velocidad máxima de la línea) y mantiene el ping bajo aunque haya otra descarga. FyahOS además amplía los búferes de red, quita el ahorro de energía del Wi-Fi y acelera las descargas de Steam."),
        Setting("mitigations", "Avanzado", "Mitigaciones de seguridad de CPU", "on",
                [("on", "Activadas (seguro)"), ("off", "Desactivadas (+rendimiento, -seguridad)")],
                "Desactivarlas da un 2-10% más en CPUs antiguas, pero expone el equipo a Spectre/Meltdown. No recomendado.",
                restart=True, advanced=True),
    ]

    return Plan(profile=profile, cpu_tier=ct, gpu_tier=gt, overall_tier=overall,
                game_resolution=f"{render_w}x{render_h}" + (f" → {disp.width}x{disp.height} (FSR)" if upscale else ""),
                game_preset=presets[level], target_fps=target_fps, launch_options=" ".join(launch),
                settings=s, notes=notes)
