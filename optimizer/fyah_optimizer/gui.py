"""Interfaz gráfica de FyahOS Optimizer (PySide6 / Qt 6)."""
from __future__ import annotations

import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

from PySide6.QtCore import QProcess, Qt, QSize
from PySide6.QtGui import QGuiApplication, QIcon
from PySide6.QtSvgWidgets import QSvgWidget
from PySide6.QtWidgets import (QApplication, QButtonGroup, QCheckBox, QComboBox, QDialog, QFrame, QGridLayout,
                               QHBoxLayout, QLabel, QLineEdit, QListWidget, QListWidgetItem, QMainWindow,
                               QMessageBox, QPlainTextEdit, QPushButton, QRadioButton, QScrollArea, QStackedWidget,
                               QVBoxLayout, QWidget)

from . import APP_NAME, STATE_DIR, __version__, hardware
from .advisor import PROFILES, TIER_NAMES, Plan, build_plan, default_profile

BRAND_DIRS = [Path("/usr/share/fyahos/branding"), Path(__file__).resolve().parents[2] / "branding" / "svg"]
FIRST_RUN_FLAG = Path.home() / ".config" / "fyahos" / "optimizer-first-run-done"

ACCENT = "#E2621F"
QSS = f"""
* {{ font-family: 'Inter', 'Segoe UI', 'Noto Sans', sans-serif; font-size: 10.5pt; color: #ECECEC; }}
QMainWindow, QDialog, #page {{ background: #17171A; }}
#sidebar {{ background: #101012; border: none; padding: 8px 6px; }}
#sidebar::item {{ padding: 10px 14px; border-radius: 8px; margin: 2px 0; color: #BDBDBD; }}
#sidebar::item:selected {{ background: #2A1A12; color: #FFFFFF; border-left: 3px solid {ACCENT}; }}
#sidebar::item:hover {{ background: #1E1E22; }}
#card {{ background: #222227; border: 1px solid #2E2E34; border-radius: 12px; }}
#title {{ font-size: 20pt; font-weight: 600; }}
#subtitle, #reason {{ color: #A0A0A8; }}
#big {{ font-size: 22pt; font-weight: 700; color: {ACCENT}; }}
QPushButton {{ background: #2C2C33; border: 1px solid #3A3A42; border-radius: 8px; padding: 8px 16px; }}
QPushButton:hover {{ background: #36363E; }}
QPushButton#primary {{ background: {ACCENT}; border: none; color: white; font-weight: 600; }}
QPushButton#primary:hover {{ background: #F07330; }}
QPushButton:disabled {{ background: #26262B; color: #707078; }}
QComboBox, QLineEdit {{ background: #2A2A30; border: 1px solid #3A3A42; border-radius: 6px; padding: 6px 10px; }}
QComboBox QAbstractItemView {{ background: #2A2A30; selection-background-color: {ACCENT}; }}
QRadioButton::indicator:checked, QCheckBox::indicator:checked {{ background: {ACCENT}; border-radius: 7px; }}
QPlainTextEdit {{ background: #0F0F11; border-radius: 8px; font-family: monospace; font-size: 9pt; }}
QScrollArea {{ border: none; background: transparent; }}
"""


def brand(name: str) -> str:
    for d in BRAND_DIRS:
        if (d / name).exists():
            return str(d / name)
    return ""


def card(*widgets, layout=None) -> QFrame:
    f = QFrame()
    f.setObjectName("card")
    lay = layout or QVBoxLayout()
    lay.setContentsMargins(18, 16, 18, 16)
    f.setLayout(lay)
    for w in widgets:
        lay.addWidget(w)
    return f


def label(text: str, obj: str = "", wrap: bool = True) -> QLabel:
    lb = QLabel(text)
    if obj:
        lb.setObjectName(obj)
    lb.setWordWrap(wrap)
    return lb


def load_state() -> dict:
    try:
        return json.loads((Path(STATE_DIR) / "state.json").read_text())
    except (OSError, ValueError):
        return {}


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(APP_NAME)
        self.setMinimumSize(QSize(980, 640))
        self.hw = hardware.scan()
        self.state = load_state()
        self.profile = self.state.get("plan", {}).get("profile") or default_profile(self.hw)
        self.plan: Plan = build_plan(self.hw, self.profile)
        self.combos: dict[str, QComboBox] = {}
        self.proc: QProcess | None = None

        root = QWidget()
        h = QHBoxLayout(root)
        h.setContentsMargins(0, 0, 0, 0)
        h.setSpacing(0)

        side = QVBoxLayout()
        side.setContentsMargins(0, 0, 0, 0)
        logo_wrap = QWidget()
        logo_wrap.setStyleSheet("background:#101012;")
        lw = QVBoxLayout(logo_wrap)
        lw.setContentsMargins(20, 20, 20, 8)
        if brand("fyahos-emblem.svg"):
            svg = QSvgWidget(brand("fyahos-emblem.svg"))
            svg.setFixedSize(84, 84)
            lw.addWidget(svg, alignment=Qt.AlignHCenter)
        lw.addWidget(label("Optimizer", "subtitle"), alignment=Qt.AlignHCenter)
        side.addWidget(logo_wrap)

        self.nav = QListWidget()
        self.nav.setObjectName("sidebar")
        self.nav.setFixedWidth(210)
        for t in ["Resumen", "Hardware", "Ajustes", "Juegos", "Registro"]:
            QListWidgetItem(t, self.nav)
        side.addWidget(self.nav)
        sw = QWidget()
        sw.setLayout(side)
        sw.setFixedWidth(210)
        h.addWidget(sw)

        self.stack = QStackedWidget()
        h.addWidget(self.stack, 1)
        self.setCentralWidget(root)
        self.nav.currentRowChanged.connect(self.stack.setCurrentIndex)
        self.rebuild()
        self.nav.setCurrentRow(0)

    # ------------------------------------------------------------ páginas
    def rebuild(self):
        cur = self.stack.currentIndex()
        while self.stack.count():
            w = self.stack.widget(0)
            self.stack.removeWidget(w)
            w.deleteLater()
        for page in (self.page_summary(), self.page_hardware(), self.page_settings(), self.page_games(), self.page_log()):
            sc = QScrollArea()
            sc.setWidgetResizable(True)
            page.setObjectName("page")
            sc.setWidget(page)
            self.stack.addWidget(sc)
        self.stack.setCurrentIndex(max(0, cur))

    def _page(self, title: str, subtitle: str) -> tuple[QWidget, QVBoxLayout]:
        w = QWidget()
        v = QVBoxLayout(w)
        v.setContentsMargins(32, 28, 32, 28)
        v.setSpacing(14)
        v.addWidget(label(title, "title"))
        v.addWidget(label(subtitle, "subtitle"))
        return w, v

    def page_summary(self) -> QWidget:
        p = self.plan
        w, v = self._page("Tu equipo está listo para jugar",
                          "FyahOS ha analizado tu hardware y ha elegido los ajustes más adecuados. "
                          "Puedes cambiar el perfil o ajustar cada opción a tu gusto.")
        grid = QGridLayout()
        grid.setSpacing(12)
        stats = [("Procesador", TIER_NAMES[p.cpu_tier], self.hw.cpu.model),
                 ("Gráfica", TIER_NAMES[p.gpu_tier], self.hw.main_gpu.name),
                 ("Calidad en juegos", p.game_preset, p.game_resolution),
                 ("FPS objetivo", str(p.target_fps), f"Pantalla a {self.hw.display.refresh} Hz")]
        for i, (k, big, small) in enumerate(stats):
            grid.addWidget(card(label(k, "subtitle"), label(big, "big"), label(small, "reason")), i // 2, i % 2)
        v.addLayout(grid)

        prof = QVBoxLayout()
        prof.addWidget(label("<b>Perfil</b>"))
        self.prof_group = QButtonGroup(w)
        for key, text in PROFILES.items():
            rb = QRadioButton(text)
            rb.setChecked(key == self.profile)
            rb.toggled.connect(lambda on, k=key: on and self.set_profile(k))
            self.prof_group.addButton(rb)
            prof.addWidget(rb)
        v.addWidget(card(layout=prof))

        for n in p.notes:
            v.addWidget(card(label("💡 " + n)))

        applied = self.state.get("applied")
        status = ("✔ Ajustes aplicados" + (" (perfil " + self.state["plan"]["profile"] + ")" if self.state.get("plan") else "")
                  if applied else "Los ajustes aún no se han aplicado.")
        row = QHBoxLayout()
        row.addWidget(label(status, "subtitle"))
        row.addStretch()
        self.apply_btn = QPushButton("Aplicar ajustes")
        self.apply_btn.setObjectName("primary")
        self.apply_btn.clicked.connect(self.apply)
        row.addWidget(self.apply_btn)
        v.addLayout(row)
        v.addStretch()
        return w

    def page_hardware(self) -> QWidget:
        hw = self.hw
        w, v = self._page("Hardware detectado", "Esto es lo que FyahOS ha encontrado en tu equipo.")
        c = hw.cpu
        v.addWidget(card(label("<b>Procesador</b>"), label(
            f"{c.model}<br>{c.cores} núcleos / {c.threads} hilos · hasta {c.max_mhz} MHz · x86-64-v{c.x86_level}"
            + (" · núcleos híbridos P/E" if c.hybrid else "") + (f" · driver {c.scaling_driver}" if c.scaling_driver else ""),
            "reason")))
        gpu_txt = "<br>".join(f"{g.name} — {'integrada' if g.integrated else 'dedicada'}"
                              f"{f', {g.vram_mb // 1024} GB VRAM' if g.vram_mb >= 1024 else ''}"
                              f"{f', driver {g.driver}' if g.driver else ''}" for g in hw.gpus) or "No detectada"
        gpu_txt += f"<br>Vulkan: {'sí' if hw.vulkan else 'no'}"
        v.addWidget(card(label("<b>Gráficos</b>"), label(gpu_txt, "reason")))
        v.addWidget(card(label("<b>Memoria</b>"), label(f"{round(hw.ram_mb / 1024)} GB de RAM", "reason")))
        disks = "<br>".join(f"{d.name}: {d.kind.upper()} de {d.size_gb} GB{' (sistema)' if d.is_root else ''}" for d in hw.disks)
        v.addWidget(card(label("<b>Almacenamiento</b>"), label(disks or "—", "reason")))
        d = hw.display
        v.addWidget(card(label("<b>Pantalla y sistema</b>"), label(
            f"{d.width}x{d.height} a {d.refresh} Hz · {'Portátil' if hw.laptop else 'Sobremesa'}"
            f"{' · Máquina virtual' if hw.vm else ''} · núcleo {hw.kernel}"
            f"{' · equipo modesto (perfil Ligero recomendado)' if hw.is_old else ''}", "reason")))
        rescan = QPushButton("Volver a escanear")
        rescan.clicked.connect(self.rescan)
        v.addWidget(rescan, alignment=Qt.AlignLeft)
        v.addStretch()
        return w

    def page_settings(self) -> QWidget:
        w, v = self._page("Ajustes", "Cada ajuste explica por qué se ha elegido. Los marcados con ⟳ requieren reiniciar.")
        adv = QCheckBox("Mostrar ajustes avanzados")
        v.addWidget(adv)
        self.combos.clear()
        adv_cards = []
        groups: dict[str, list] = {}
        for s in self.plan.settings:
            groups.setdefault(s.group, []).append(s)
        for g, items in groups.items():
            v.addWidget(label(f"<b>{g}</b>"))
            for s in items:
                lay = QGridLayout()
                lay.addWidget(label(s.label + (" ⟳" if s.restart else "")), 0, 0)
                cb = QComboBox()
                seen = set()
                for val, txt in s.options:
                    if val not in seen:
                        seen.add(val)
                        cb.addItem(txt, val)
                cb.setCurrentIndex(max(0, cb.findData(s.value)))
                cb.setMinimumWidth(240)
                cb.currentIndexChanged.connect(lambda _i, s=s, cb=cb: setattr(s, "value", cb.currentData()))
                self.combos[s.id] = cb
                lay.addWidget(cb, 0, 1, alignment=Qt.AlignRight)
                lay.addWidget(label(s.reason, "reason"), 1, 0, 1, 2)
                c = card(layout=lay)
                if s.advanced:
                    c.setVisible(False)
                    adv_cards.append(c)
                v.addWidget(c)
        adv.toggled.connect(lambda on: [c.setVisible(on) for c in adv_cards])
        row = QHBoxLayout()
        reset = QPushButton("Restaurar recomendados")
        reset.clicked.connect(lambda: self.set_profile(self.profile))
        row.addWidget(reset)
        row.addStretch()
        ap = QPushButton("Aplicar ajustes")
        ap.setObjectName("primary")
        ap.clicked.connect(self.apply)
        row.addWidget(ap)
        v.addLayout(row)
        v.addStretch()
        return w

    def page_games(self) -> QWidget:
        p = self.plan
        w, v = self._page("Juegos", "Recomendaciones para tus juegos de Steam, Heroic o Lutris.")
        v.addWidget(card(label("<b>Configuración gráfica recomendada dentro del juego</b>"), label(
            f"Calidad: <b>{p.game_preset}</b> · Resolución: <b>{p.game_resolution}</b> · Límite: <b>{p.target_fps} FPS</b><br>"
            "Activa FSR, DLSS o XeSS en modo «Calidad» si el juego lo ofrece.", "reason")))
        line = QLineEdit(p.launch_options)
        line.setReadOnly(True)
        copy = QPushButton("Copiar")
        copy.clicked.connect(lambda: QGuiApplication.clipboard().setText(line.text()))
        row = QHBoxLayout()
        row.addWidget(line, 1)
        row.addWidget(copy)
        lay = QVBoxLayout()
        lay.addWidget(label("<b>Opciones de lanzamiento para Steam</b>"))
        lay.addWidget(label("Steam → clic derecho en el juego → Propiedades → Opciones de lanzamiento. "
                            "El lanzador de FyahOS aplica la resolución reducida con FSR, el límite de FPS, "
                            "GameMode y NTSYNC según tu equipo. Para un juego concreto puedes forzar, por ejemplo, "
                            "<code>FYAH_ESCALA=50 FYAH_FPS=30 fyah-juego %command%</code>.", "reason"))
        lay.addLayout(row)
        v.addWidget(card(layout=lay))
        v.addWidget(card(label("<b>Atajos durante la partida</b>"), label(
            "<b>Meta + G</b>: panel de rendimiento (oculto → solo FPS → completo con CPU, GPU y temperaturas)<br>"
            "Mayús derecha + F12: mostrar u ocultar el panel al momento<br>"
            "Mayús izquierda + F1: activar o quitar el límite de FPS", "reason")))
        v.addWidget(card(label("<b>Análisis de partidas</b>"), label(
            "Los juegos lanzados con fyah-juego graban un registro de rendimiento. Al cerrar el juego, FyahOS "
            "explica la causa de las caídas (gráfica, procesador, temperatura, memoria o shaders) y ajusta ese "
            "juego para la siguiente partida. Puedes repetir el último análisis con «fyah-analizar».", "reason")))
        v.addWidget(card(label("<b>Compatibilidad</b>"), label(
            "Los juegos y programas de Windows se ejecutan con Proton (Steam) y Wine (doble clic en cualquier .exe). "
            "Los juegos con antitrampas a nivel de núcleo (Valorant, Fortnite, algunos Call of Duty) no funcionan "
            "en Linux. Consulta protondb.com antes de comprar un juego.", "reason")))
        v.addStretch()
        return w

    def page_log(self) -> QWidget:
        w, v = self._page("Registro", "Detalle técnico de lo último que se aplicó.")
        self.log = QPlainTextEdit()
        self.log.setReadOnly(True)
        self.log.setPlainText("\n".join(self.state.get("log", ["Todavía no se ha aplicado nada."])))
        self.log.setMinimumHeight(420)
        v.addWidget(self.log)
        return w

    # ------------------------------------------------------------ acciones
    def set_profile(self, key: str):
        self.profile = key
        self.plan = build_plan(self.hw, key)
        self.rebuild()

    def rescan(self):
        self.hw = hardware.scan()
        self.set_profile(self.profile)

    def apply(self):
        if self.proc:
            return
        req = {"profile": self.profile, "values": self.plan.values(), "launch_options": self.plan.launch_options}
        fd, path = tempfile.mkstemp(prefix="fyah-", suffix=".json")
        with os.fdopen(fd, "w") as f:
            json.dump(req, f)
        helper = shutil.which("fyah-optimizer-helper") or "/usr/bin/fyah-optimizer-helper"
        self.proc = QProcess(self)
        self.proc.finished.connect(lambda code, _s: self.applied(code, path))
        self.proc.start("pkexec", [helper, "apply", path])
        self.statusBar().showMessage("Aplicando ajustes…")

    def applied(self, code: int, path: str):
        out = bytes(self.proc.readAllStandardOutput()).decode() + bytes(self.proc.readAllStandardError()).decode()
        self.proc = None
        try:
            os.unlink(path)
        except OSError:
            pass
        self.state = load_state()
        self.rebuild()
        if code == 0:
            QProcess.startDetached("fyah-session-tweaks", [])  # efectos e indexador, sin cerrar sesión
            msg = "Ajustes aplicados correctamente."
            if "REINICIO_NECESARIO" in out:
                msg += "\n\nReinicia el equipo para completar los cambios del núcleo o del driver gráfico."
            QMessageBox.information(self, APP_NAME, msg)
        elif code in (126, 127):
            QMessageBox.warning(self, APP_NAME, "No se concedieron permisos de administrador. No se ha cambiado nada.")
        else:
            QMessageBox.critical(self, APP_NAME, "No se pudieron aplicar los ajustes:\n\n" + out[-1500:])
        self.statusBar().showMessage("Listo", 4000)


class FirstRunDialog(QDialog):
    """Se muestra en el primer inicio de sesión: resume lo que el servicio de primer arranque ya aplicó."""

    def __init__(self):
        super().__init__()
        self.setWindowTitle("Bienvenido a FyahOS")
        self.setFixedWidth(560)
        self.open_full = False
        hw = hardware.scan()
        state = load_state()
        prof = state.get("plan", {}).get("profile") or default_profile(hw)
        plan = build_plan(hw, prof)
        v = QVBoxLayout(self)
        v.setContentsMargins(32, 28, 32, 24)
        v.setSpacing(12)
        if brand("fyahos-logo-full.svg"):
            s = QSvgWidget(brand("fyahos-logo-full.svg"))
            s.setFixedSize(150, 154)
            v.addWidget(s, alignment=Qt.AlignHCenter)
        v.addWidget(label("Tu equipo ya está optimizado", "title"), alignment=Qt.AlignHCenter)
        done = bool(state.get("applied"))
        v.addWidget(label(
            (f"FyahOS ha escaneado tu hardware y ha aplicado el perfil <b>{prof}</b>:" if done else
             "FyahOS ha escaneado tu hardware. Pulsa «Ver y ajustar» para aplicar el perfil recomendado:"),
            "subtitle"))
        v.addWidget(card(label(
            f"🖥  {hw.cpu.model}<br>🎮  {hw.main_gpu.name}<br>🧠  {round(hw.ram_mb / 1024)} GB RAM · "
            f"{hw.display.width}x{hw.display.height} a {hw.display.refresh} Hz<br><br>"
            f"En juegos: calidad <b>{plan.game_preset}</b>, {plan.game_resolution}, hasta {plan.target_fps} FPS.",
            "reason")))
        row = QHBoxLayout()
        more = QPushButton("Ver y ajustar")
        more.clicked.connect(self._more)
        ok = QPushButton("¡A jugar!")
        ok.setObjectName("primary")
        ok.clicked.connect(self.accept)
        row.addWidget(more)
        row.addStretch()
        row.addWidget(ok)
        v.addLayout(row)

    def _more(self):
        self.open_full = True
        self.accept()


def run(first_run: bool = False) -> int:
    app = QApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    app.setApplicationVersion(__version__)
    app.setDesktopFileName("fyah-optimizer")
    app.setStyleSheet(QSS)
    icon = brand("fyahos-emblem.svg")
    if icon:
        app.setWindowIcon(QIcon(icon))
    if first_run:
        if FIRST_RUN_FLAG.exists():
            return 0
        dlg = FirstRunDialog()
        dlg.exec()
        FIRST_RUN_FLAG.parent.mkdir(parents=True, exist_ok=True)
        FIRST_RUN_FLAG.touch()
        if not dlg.open_full:
            return 0
    win = MainWindow()
    win.show()
    return app.exec()
