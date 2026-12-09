#!/usr/bin/env python3
"""Vectoriza el logo original de FyahOS (PNG) a SVG limpio.

Separa tres piezas: el anillo, la llama y el logotipo "FyahOS", para poder
usarlas por separado (icono del menú inicio, splash de arranque, instalador).
Uso: vectorize_logo.py logo.png carpeta_salida
"""
import sys
from pathlib import Path

import cv2
import numpy as np

SCALE = 3  # trabajar a 3x para obtener curvas suaves


def mask_from_png(path: Path) -> np.ndarray:
    img = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
    if img.shape[2] == 4:
        alpha = img[:, :, 3].astype(np.float32) / 255
        bgr = img[:, :, :3].astype(np.float32)
        bgr = bgr * alpha[..., None] + 255 * (1 - alpha[..., None])
        img = bgr.astype(np.uint8)
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    # Tinta = todo lo que tenga color o sea oscuro (incluye las grietas de la llama).
    ink = ((hsv[:, :, 1] > 70) | (hsv[:, :, 2] < 120)).astype(np.uint8) * 255
    ink = cv2.resize(ink, None, fx=SCALE, fy=SCALE, interpolation=cv2.INTER_CUBIC)
    ink = cv2.GaussianBlur(ink, (0, 0), SCALE * 0.9)
    _, ink = cv2.threshold(ink, 127, 255, cv2.THRESH_BINARY)
    ink = cv2.morphologyEx(ink, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    return ink


def contour_to_path(cnt: np.ndarray) -> str:
    eps = 0.45 * SCALE
    pts = cv2.approxPolyDP(cnt, eps, True).reshape(-1, 2).astype(float) / SCALE
    n = len(pts)
    if n < 3:
        return ""
    # Catmull-Rom -> Bézier cúbica cerrada
    d = [f"M{pts[0][0]:.2f},{pts[0][1]:.2f}"]
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        seg = np.linalg.norm(p2 - p1)
        t = 6.0 if seg < 12 else 10.0  # menos tensión en tramos largos para no "hinchar" las rectas
        c1 = p1 + (p2 - p0) / t
        c2 = p2 - (p3 - p1) / t
        d.append(f"C{c1[0]:.2f},{c1[1]:.2f} {c2[0]:.2f},{c2[1]:.2f} {p2[0]:.2f},{p2[1]:.2f}")
    d.append("Z")
    return "".join(d)


def paths_for_region(mask: np.ndarray, min_area: float) -> str:
    cnts, _ = cv2.findContours(mask, cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    parts = []
    for c in cnts:
        if cv2.contourArea(c) < min_area * SCALE * SCALE:
            continue
        p = contour_to_path(c)
        if p:
            parts.append(p)
    return "".join(parts)


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    ink = mask_from_png(src)

    n, labels, stats, cents = cv2.connectedComponentsWithStats(ink, 8)
    ring_m = np.zeros_like(ink); flame_m = np.zeros_like(ink); text_m = np.zeros_like(ink)
    big = max(range(1, n), key=lambda i: stats[i, cv2.CC_STAT_WIDTH] * stats[i, cv2.CC_STAT_HEIGHT])
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] < 20 * SCALE * SCALE:
            continue
        sel = labels == i
        if i == big:
            ring_m[sel] = 255
        elif cents[i][1] > 650 * SCALE:
            text_m[sel] = 255
        else:
            flame_m[sel] = 255
    ring = paths_for_region(ring_m, 200)
    flame = paths_for_region(flame_m, 100)
    text = paths_for_region(text_m, 30)

    defs = """<defs>
    <linearGradient id="fyah" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#F7943A"/>
      <stop offset="0.55" stop-color="#E2621F"/>
      <stop offset="1" stop-color="#B8441A"/>
    </linearGradient>
  </defs>"""

    def svg(vb, body):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}">\n  {defs}\n'
                f'{body}\n</svg>\n')

    ring_el = f'  <path fill="#C4531E" fill-rule="evenodd" d="{ring}"/>'
    flame_el = f'  <path fill="url(#fyah)" fill-rule="evenodd" d="{flame}"/>'
    text_el = f'  <path fill="#C9541D" fill-rule="evenodd" d="{text}"/>'

    (out / "fyahos-logo-full.svg").write_text(svg("60 50 904 930", "\n".join([ring_el, flame_el, text_el])))
    (out / "fyahos-emblem.svg").write_text(svg("200 60 625 630", "\n".join([ring_el, flame_el])))
    (out / "fyahos-flame.svg").write_text(svg("330 110 360 500", flame_el))
    (out / "fyahos-wordmark.svg").write_text(svg("85 640 860 310", text_el))
    # versiones blancas para fondos oscuros
    white = lambda s: s.replace('fill="#C4531E"', 'fill="#FFFFFF"').replace('fill="#C9541D"', 'fill="#FFFFFF"')  # noqa: E731
    (out / "fyahos-logo-full-light.svg").write_text(white(svg("60 50 904 930", "\n".join([ring_el, flame_el, text_el]))))
    (out / "fyahos-wordmark-light.svg").write_text(white(svg("85 640 860 310", text_el)))
    print("ok", len(ring), len(flame), len(text))


if __name__ == "__main__":
    main()
