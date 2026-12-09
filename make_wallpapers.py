#!/usr/bin/env python3
"""Genera los fondos de FyahOS.

- Pantalla de bloqueo: diseñada a juego con el eclipse del fondo del león.
- Escritorio: recorta la imagen original (fyahos-desktop-original.png) a 16:9 en 3 resoluciones.

Uso: make_wallpapers.py carpeta_svg carpeta_wallpapers
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import cv2
import numpy as np

W, H = 3840, 2160
rng = np.random.default_rng(29)


def render_svg(svg: Path, height: int) -> np.ndarray:
    with tempfile.NamedTemporaryFile(suffix=".png") as t:
        subprocess.run(["rsvg-convert", "-h", str(height), str(svg), "-o", t.name], check=True)
        return cv2.imread(t.name, cv2.IMREAD_UNCHANGED)


def base(top, bottom, glow_center, glow_color, glow_r):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    t = (yy / H)[..., None]
    img = np.array(top, np.float32) * (1 - t) + np.array(bottom, np.float32) * t
    cx, cy = glow_center[0] * W, glow_center[1] * H
    d = np.sqrt(((xx - cx) / W) ** 2 + ((yy - cy) / H) ** 2) / glow_r
    img += (np.clip(1 - d, 0, 1) ** 2.2)[..., None] * np.array(glow_color, np.float32)
    return img


def embers(img, n=900, area=(0, 1), bright=1.0):
    layer = np.zeros((H, W), np.float32)
    for _ in range(n):
        x = rng.uniform(0, W)
        y = H * (area[0] + (area[1] - area[0]) * rng.beta(2.2, 1.1))  # más densas abajo
        r = rng.choice([1, 1, 2, 2, 3, 4, 6], p=[.25, .2, .2, .15, .1, .06, .04])
        a = rng.uniform(.25, 1) * bright * (y / H) ** 0.6
        cv2.circle(layer, (int(x), int(y)), int(r), float(a), -1, cv2.LINE_AA)
    for _ in range(n // 25):  # unas pocas chispas con estela
        x, y = rng.uniform(0, W), rng.uniform(H * .35, H)
        L = rng.uniform(12, 40)
        dx = rng.uniform(-.35, .35) * L
        cv2.line(layer, (int(x), int(y)), (int(x + dx), int(y - L)), float(rng.uniform(.2, .6) * bright), 2, cv2.LINE_AA)
    bloom = cv2.GaussianBlur(layer, (0, 0), 9) * 2.2 + cv2.GaussianBlur(layer, (0, 0), 40) * 1.5
    core = cv2.GaussianBlur(layer, (0, 0), 1.2)
    img += bloom[..., None] * np.array([30, 110, 255], np.float32) * .55 + core[..., None] * np.array([170, 225, 255], np.float32)
    return img


def smoke(img, strength=10):
    noise = rng.normal(0, 1, (H // 32, W // 32)).astype(np.float32)
    noise = cv2.GaussianBlur(cv2.resize(noise, (W, H), interpolation=cv2.INTER_CUBIC), (0, 0), 60)
    noise = (noise - noise.min()) / (np.ptp(noise) + 1e-6)
    img += (noise ** 2)[..., None] * np.array([12, 20, 40], np.float32) * strength / 10
    return img


def ring(img, cx, cy, r, width=10, color=(40, 90, 255), glow=1.0):
    layer = np.zeros((H, W), np.float32)
    cv2.circle(layer, (int(cx), int(cy)), int(r), 1.0, width, cv2.LINE_AA)
    halo = cv2.GaussianBlur(layer, (0, 0), 18) * 3 + cv2.GaussianBlur(layer, (0, 0), 90) * 4
    img += (halo * glow)[..., None] * np.array(color, np.float32) * .6
    img += cv2.GaussianBlur(layer, (0, 0), 2)[..., None] * np.array([120, 170, 255], np.float32)
    return img


def place(img, rgba, cx, cy, glow=1.0, opacity=1.0):
    fh, fw = rgba.shape[:2]
    x0, y0 = int(cx - fw / 2), int(cy - fh / 2)
    alpha = rgba[:, :, 3].astype(np.float32) / 255
    big = np.zeros((H, W), np.float32)
    big[y0:y0 + fh, x0:x0 + fw] = alpha
    halo = cv2.GaussianBlur(big, (0, 0), 80) * 1.6 + cv2.GaussianBlur(big, (0, 0), 260) * 1.2
    img += halo[..., None] * np.array([20, 80, 220], np.float32) * glow
    a = (alpha * opacity)[..., None]
    img[y0:y0 + fh, x0:x0 + fw] = img[y0:y0 + fh, x0:x0 + fw] * (1 - a) + rgba[:, :, :3].astype(np.float32) * a
    return img


def finish(img, vignette=0.55):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
    img *= (1 - vignette * np.clip(d - .35, 0, 1) ** 1.6)[..., None]
    img += rng.normal(0, 1.6, img.shape).astype(np.float32)  # grano fino: evita bandas
    return np.clip(img, 0, 255).astype(np.uint8)


def main():
    svg, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)

    flame = render_svg(svg / "fyahos-flame.svg", 880)
    img = base((8, 6, 14), (6, 8, 34), (.76, .55), (18, 30, 150), .55)
    img = smoke(img, 9)
    img = ring(img, W * .76, H * .52, 640, width=14, color=(30, 60, 255), glow=.9)
    img = embers(img, n=650, area=(.15, 1), bright=.8)
    img = place(img, flame, int(W * .76), int(H * .53), glow=.8, opacity=.95)
    cv2.imwrite(str(out / "fyahos-lockscreen.jpg"), finish(img, .6), [cv2.IMWRITE_JPEG_QUALITY, 94])

    orig = out / "fyahos-desktop-original.png"
    if orig.exists():
        im = cv2.imread(str(orig))
        h, w = im.shape[:2]
        nh = int(w * 9 / 16)
        y = max(0, h - nh - 20)  # conserva la parte de abajo (patas del león y logo)
        crop = im[y:y + nh]
        for rw, rh in [(3840, 2160), (2560, 1440), (1920, 1080)]:
            cv2.imwrite(str(out / f"fyahos-desktop-{rw}x{rh}.jpg"),
                        cv2.resize(crop, (rw, rh), interpolation=cv2.INTER_LANCZOS4), [cv2.IMWRITE_JPEG_QUALITY, 94])
    print("Fondos generados en", out)


if __name__ == "__main__":
    main()
