#!/usr/bin/env python3
"""
PhotoPro uygulama ikonu (AppIcon.icns) üreticisi.
Yalnızca Python standart kütüphanesi kullanır; sandbox uyumlu .icns yedeği içerir.
"""

import math
from pathlib import Path
import struct
import subprocess
import tempfile
import zlib


RESOURCES_DIR = Path(__file__).resolve().parent.parent / 'Resources'


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def mix(a: float, b: float, t: float) -> float:
    return a * (1.0 - t) + b * t


def sd_rounded_box(px: float, py: float, bx: float, by: float, r: float) -> float:
    qx = abs(px) - bx + r
    qy = abs(py) - by + r
    out_d = math.hypot(max(qx, 0.0), max(qy, 0.0))
    in_d = min(max(qx, qy), 0.0)
    return out_d + in_d - r


def write_png_rgba(path: Path, size: int, rows: list[bytes]) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', crc)

    raw = b''.join(b'\x00' + r for r in rows)
    ihdr = struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b'')
    path.write_bytes(png)


def render_master_icon(size: int = 512) -> list[bytes]:
    """Koyu cam prizma + ışıklı kamera diyafram halkalı PhotoPro ikonu üretir."""
    rows: list[bytes] = []
    half = size * 0.5
    box_half = size * 0.415
    corner_r = size * 0.19
    aa = 1.4

    outer_ring_r = size * 0.22
    outer_ring_w = size * 0.036
    inner_lens_r = size * 0.125
    iris_r = size * 0.055

    for y in range(size):
        row = bytearray(size * 4)
        py = y + 0.5 - half
        ny = (y + 0.5) / size

        for x in range(size):
            px = x + 0.5 - half
            nx = (x + 0.5) / size

            d_box = sd_rounded_box(px, py, box_half, box_half, corner_r)
            bg_alpha = 1.0 - smoothstep(-aa, aa, d_box)
            if bg_alpha <= 0.001:
                continue

            # Derin koyu cam arka plan + renk spektrumu parıltısı
            r = mix(15.0, 9.0, ny)
            g = mix(20.0, 12.0, ny)
            b = mix(36.0, 22.0, ny)

            glow_tl = math.exp(-math.hypot(nx - 0.26, ny - 0.24) * 3.0) * 0.65
            glow_br = math.exp(-math.hypot(nx - 0.74, ny - 0.76) * 3.0) * 0.45
            r += glow_tl * 70.0 + glow_br * 120.0
            g += glow_tl * 110.0 + glow_br * 55.0
            b += glow_tl * 215.0 + glow_br * 195.0

            # Cam kenar çizgisi
            border_band = math.exp(-abs(d_box + 2.2) * 0.55) * (0.30 if py < 0 else 0.15)
            r = mix(r, 215.0, border_band)
            g = mix(g, 232.0, border_band)
            b = mix(b, 255.0, border_band)

            dist = math.hypot(px, py)
            angle = math.atan2(py, px)

            # Dış diyafram halkası (mavi-camgöbeği-mor spektrum)
            d_ring = abs(dist - outer_ring_r) - outer_ring_w
            ring_cov = 1.0 - smoothstep(-aa, aa, d_ring)
            if ring_cov > 0.0:
                ang_t = 0.5 + 0.5 * math.sin(angle * 2.0 + 0.6)
                rr = mix(82.0, 48.0, ang_t)
                rg = mix(132.0, 208.0, ang_t)
                rb = mix(255.0, 250.0, ang_t)
                r = mix(r, rr, ring_cov)
                g = mix(g, rg, ring_cov)
                b = mix(b, rb, ring_cov)

            # İç cam lens diski
            d_lens = dist - inner_lens_r
            lens_cov = 1.0 - smoothstep(-aa, aa, d_lens)
            if lens_cov > 0.0:
                lr = mix(24.0, 62.0, clamp(1.0 - dist / inner_lens_r))
                lg = mix(42.0, 155.0, clamp(1.0 - dist / inner_lens_r))
                lb = mix(78.0, 235.0, clamp(1.0 - dist / inner_lens_r))
                r = mix(r, lr, lens_cov * 0.9)
                g = mix(g, lg, lens_cov * 0.9)
                b = mix(b, lb, lens_cov * 0.9)

            # Merkez ışık çekirdeği
            d_iris = dist - iris_r
            iris_cov = 1.0 - smoothstep(-aa, aa, d_iris)
            if iris_cov > 0.0:
                r = mix(r, 210.0, iris_cov * 0.85)
                g = mix(g, 240.0, iris_cov * 0.85)
                b = mix(b, 255.0, iris_cov * 0.85)

            # Üst sol lens yansıması (specularity)
            d_spec = math.hypot(px + size * 0.055, py + size * 0.060) - size * 0.032
            spec_cov = 1.0 - smoothstep(-aa, aa, d_spec)
            if spec_cov > 0.0:
                r = mix(r, 255.0, spec_cov * 0.88)
                g = mix(g, 255.0, spec_cov * 0.88)
                b = mix(b, 255.0, spec_cov * 0.88)

            # Sağ üst parıltı yıldızı (AI kıvılcımı)
            sx = px - size * 0.21
            sy = py + size * 0.21
            star_d = (abs(sx) * abs(sy)) ** 0.5 + 0.18 * (abs(sx) + abs(sy)) - size * 0.034
            star_cov = 1.0 - smoothstep(-aa * 0.8, aa * 0.8, star_d)
            if star_cov > 0.0 and abs(sx) < size * 0.085 and abs(sy) < size * 0.085:
                r = mix(r, 255.0, star_cov)
                g = mix(g, 245.0, star_cov)
                b = mix(b, 210.0, star_cov)

            idx = x * 4
            row[idx] = int(clamp(r, 0.0, 255.0))
            row[idx + 1] = int(clamp(g, 0.0, 255.0))
            row[idx + 2] = int(clamp(b, 0.0, 255.0))
            row[idx + 3] = int(clamp(bg_alpha * 255.0, 0.0, 255.0))

        rows.append(bytes(row))
    return rows


def downsample_png_rgba(rows: list[bytes], src_size: int, dst_size: int) -> list[bytes]:
    if dst_size == src_size:
        return rows
    out_rows: list[bytes] = []
    scale = src_size / dst_size
    for dy in range(dst_size):
        sy0 = int(dy * scale)
        sy1 = min(src_size, max(sy0 + 1, int((dy + 1) * scale)))
        row = bytearray(dst_size * 4)
        for dx in range(dst_size):
            sx0 = int(dx * scale)
            sx1 = min(src_size, max(sx0 + 1, int((dx + 1) * scale)))
            acc_r = acc_g = acc_b = acc_a = count = 0
            for sy in range(sy0, sy1):
                src_row = rows[sy]
                for sx in range(sx0, sx1):
                    idx = sx * 4
                    acc_r += src_row[idx]
                    acc_g += src_row[idx + 1]
                    acc_b += src_row[idx + 2]
                    acc_a += src_row[idx + 3]
                    count += 1
            if count > 0:
                d_idx = dx * 4
                row[d_idx] = acc_r // count
                row[d_idx + 1] = acc_g // count
                row[d_idx + 2] = acc_b // count
                row[d_idx + 3] = acc_a // count
        out_rows.append(bytes(row))
    return out_rows


def write_icns_from_pngs(out_icns: Path, png_map: dict[bytes, bytes]) -> None:
    chunks = bytearray()
    for os_type, png_bytes in png_map.items():
        chunks.extend(os_type)
        chunks.extend(struct.pack('>I', 8 + len(png_bytes)))
        chunks.extend(png_bytes)
    out_icns.write_bytes(b'icns' + struct.pack('>I', 8 + len(chunks)) + bytes(chunks))


def generate_app_icon(out_icns: Path) -> None:
    out_icns.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir='/tmp') as tmp:
        tmp_path = Path(tmp)
        master_size = 512
        rows = render_master_icon(master_size)

        png_by_size: dict[int, bytes] = {}
        for px in (16, 32, 64, 128, 256, 512):
            p = tmp_path / f'icon_{px}.png'
            write_png_rgba(p, px, downsample_png_rgba(rows, master_size, px))
            png_by_size[px] = p.read_bytes()

        iconset_dir = tmp_path / 'AppIcon.iconset'
        iconset_dir.mkdir(parents=True, exist_ok=True)
        for fname, px in [
            ('icon_16x16.png', 16),
            ('icon_16x16@2x.png', 32),
            ('icon_32x32.png', 32),
            ('icon_32x32@2x.png', 64),
            ('icon_128x128.png', 128),
            ('icon_128x128@2x.png', 256),
            ('icon_256x256.png', 256),
            ('icon_256x256@2x.png', 512),
            ('icon_512x512.png', 512),
            ('icon_512x512@2x.png', 512),
        ]:
            (iconset_dir / fname).write_bytes(png_by_size[px])

        try:
            subprocess.run(
                ['/usr/bin/iconutil', '-c', 'icns', str(iconset_dir), '-o', str(out_icns)],
                check=True,
                capture_output=True
            )
        except subprocess.CalledProcessError:
            write_icns_from_pngs(
                out_icns,
                {
                    b'icp4': png_by_size[16],
                    b'ic11': png_by_size[32],
                    b'icp5': png_by_size[32],
                    b'ic12': png_by_size[64],
                    b'ic07': png_by_size[128],
                    b'ic13': png_by_size[256],
                    b'ic08': png_by_size[256],
                    b'ic14': png_by_size[512],
                    b'ic09': png_by_size[512],
                }
            )


if __name__ == '__main__':
    generate_app_icon(RESOURCES_DIR / 'AppIcon.icns')
    print('PhotoPro uygulama ikonu oluşturuldu: Resources/AppIcon.icns')
