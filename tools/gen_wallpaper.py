#!/usr/bin/env python3
"""
Native 1080x2232 sci-fi OLED wallpaper generator for Meizu 16s Pro (m1973).
Renders crisp vector typography ("追求源于热爱") via PangoCairo + Noto Sans CJK SC
with true #000000 OLED edge bleed for seamless rounded-bezel integration.
"""
import math
import os
import sys

import cairo
import gi
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo

W, H = 1080, 2232
CX, CY = 540.0, 1340.0

AUTHOR = os.environ.get("OS_AUTHOR", "HG-ha")
VERSION = os.environ.get("OS_VERSION", "7.4-m1973.1")
OUT_PATH = sys.argv[1] if len(sys.argv) > 1 else "/root/wallpaper.png"


def make_layout(ctx, text, font_desc, letter_spacing_pt=0.0):
    layout = PangoCairo.create_layout(ctx)
    desc = Pango.FontDescription.from_string(font_desc)
    layout.set_font_description(desc)
    if letter_spacing_pt > 0:
        attrs = Pango.AttrList()
        attrs.insert(Pango.attr_letter_spacing_new(int(letter_spacing_pt * Pango.SCALE)))
        layout.set_attributes(attrs)
    layout.set_text(text, -1)
    layout.set_alignment(Pango.Alignment.CENTER)
    _, logical = layout.get_pixel_extents()
    return layout, logical.width, logical.height


def draw_centered_text(ctx, text, font_desc, y, letter_spacing_pt=0.0,
                       rgba=(1, 1, 1, 1), glow=None, gradient=None):
    layout, tw, th = make_layout(ctx, text, font_desc, letter_spacing_pt)
    tx = (W - tw) / 2.0
    ty = y - th / 2.0

    if glow is not None:
        gr, gg, gb, ga, passes = glow
        for step in range(passes, 0, -1):
            rad = step * 2.4
            alpha = ga * (0.28 / step)
            ctx.save()
            ctx.set_source_rgba(gr, gg, gb, alpha)
            for dx, dy in (
                (-rad, 0), (rad, 0), (0, -rad), (0, rad),
                (-rad * 0.7, -rad * 0.7), (rad * 0.7, -rad * 0.7),
                (-rad * 0.7, rad * 0.7), (rad * 0.7, rad * 0.7),
            ):
                ctx.move_to(tx + dx, ty + dy)
                PangoCairo.show_layout(ctx, layout)
            ctx.restore()

    ctx.save()
    ctx.move_to(tx, ty)
    if gradient is not None:
        pat = cairo.LinearGradient(0, ty, 0, ty + th)
        for stop, col in gradient:
            pat.add_color_stop_rgba(stop, *col)
        PangoCairo.layout_path(ctx, layout)
        ctx.set_source(pat)
        ctx.fill()
    else:
        ctx.set_source_rgba(*rgba)
        PangoCairo.show_layout(ctx, layout)
    ctx.restore()
    return tw, th


def main():
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
    ctx = cairo.Context(surf)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)

    # 1. Deep obsidian space backdrop
    bg = cairo.LinearGradient(0, 0, 0, H)
    bg.add_color_stop_rgb(0.0, 0.0, 0.0, 0.0)
    bg.add_color_stop_rgb(0.08, 0.008, 0.016, 0.036)
    bg.add_color_stop_rgb(0.55, 0.012, 0.028, 0.062)
    bg.add_color_stop_rgb(0.88, 0.006, 0.014, 0.032)
    bg.add_color_stop_rgb(1.0, 0.0, 0.0, 0.0)
    ctx.set_source(bg)
    ctx.rectangle(0, 0, W, H)
    ctx.fill()

    # 2. Volumetric cyan / sapphire / violet nebula fields
    for (gx, gy, r_in, r_out, col) in (
        (CX, CY - 10, 20, 620, (0.04, 0.62, 0.85, 0.30)),     # central Meizu cyan halo
        (240, 1080, 10, 560, (0.06, 0.72, 0.60, 0.16)),       # emerald upper-left nebula
        (860, 1520, 10, 640, (0.42, 0.20, 0.86, 0.26)),       # ultraviolet lower-right depth
        (740, 560, 10, 520, (0.12, 0.36, 0.82, 0.16)),        # cobalt upper accent
        (CX, CY + 20, 10, 320, (0.20, 0.86, 0.96, 0.16)),     # crisp inner optical bloom
    ):
        rad = cairo.RadialGradient(gx, gy, r_in, gx, gy, r_out)
        rad.add_color_stop_rgba(0.0, *col)
        rad.add_color_stop_rgba(0.45, col[0], col[1], col[2], col[3] * 0.38)
        rad.add_color_stop_rgba(1.0, col[0], col[1], col[2], 0.0)
        ctx.set_source(rad)
        ctx.rectangle(0, 0, W, H)
        ctx.fill()

    # 3. Diagonal optical light shaft (feathered perpendicular gradient = zero hard edges!)
    ctx.save()
    ctx.translate(CX, CY)
    ctx.rotate(math.radians(-32))
    beam = cairo.LinearGradient(-260, 0, 260, 0)
    beam.add_color_stop_rgba(0.00, 0.10, 0.82, 0.96, 0.0)
    beam.add_color_stop_rgba(0.28, 0.12, 0.82, 0.96, 0.045)
    beam.add_color_stop_rgba(0.50, 0.48, 0.90, 1.00, 0.095)
    beam.add_color_stop_rgba(0.72, 0.44, 0.36, 0.98, 0.050)
    beam.add_color_stop_rgba(1.00, 0.38, 0.24, 0.92, 0.0)
    ctx.set_source(beam)
    ctx.rectangle(-260, -1500, 520, 3000)
    ctx.fill()
    ctx.restore()

    # 4. Subtle precision dot-matrix + blueprint grid fading radially from center
    ctx.set_line_width(1.0)
    step = 54
    for x in range(step, W, step):
        dist_x = abs(x - CX) / (W * 0.55)
        alpha = max(0.0, 0.045 * (1.0 - dist_x))
        if alpha > 0.004:
            lg = cairo.LinearGradient(x, 120, x, 2060)
            lg.add_color_stop_rgba(0.0, 0.35, 0.72, 0.98, 0.0)
            lg.add_color_stop_rgba(0.58, 0.35, 0.72, 0.98, alpha)
            lg.add_color_stop_rgba(1.0, 0.35, 0.72, 0.98, 0.0)
            ctx.set_source(lg)
            ctx.move_to(x + 0.5, 120)
            ctx.line_to(x + 0.5, 2060)
            ctx.stroke()

    for y in range(180, 2020, step):
        dist_y = abs(y - CY) / 960.0
        alpha = max(0.0, 0.040 * (1.0 - dist_y))
        if alpha > 0.004:
            lg = cairo.LinearGradient(40, y, W - 40, y)
            lg.add_color_stop_rgba(0.0, 0.35, 0.72, 0.98, 0.0)
            lg.add_color_stop_rgba(0.50, 0.35, 0.72, 0.98, alpha)
            lg.add_color_stop_rgba(1.0, 0.35, 0.72, 0.98, 0.0)
            ctx.set_source(lg)
            ctx.move_to(40, y + 0.5)
            ctx.line_to(W - 40, y + 0.5)
            ctx.stroke()

    # Crisp micro-crosshairs at intersections around focal zone
    for x in range(step * 2, W - step, step * 2):
        for y in range(900, 1820, step * 2):
            d = math.hypot(x - CX, y - CY)
            if 180 < d < 540:
                a = 0.20 * (1.0 - (d - 180) / 360.0)
                ctx.set_source_rgba(0.40, 0.88, 0.98, a)
                ctx.move_to(x - 4, y + 0.5)
                ctx.line_to(x + 5, y + 0.5)
                ctx.move_to(x + 0.5, y - 4)
                ctx.line_to(x + 0.5, y + 5)
                ctx.stroke()

    # 5. Concentric precision optical rings & segmented arcs around (CX, CY)
    for r, lw, col in (
        (292, 1.4, (0.36, 0.85, 0.98, 0.22)),
        (356, 1.0, (0.58, 0.76, 1.00, 0.13)),
        (428, 1.2, (0.32, 0.74, 0.96, 0.12)),
        (492, 0.9, (0.50, 0.42, 0.95, 0.10)),
    ):
        ctx.set_line_width(lw)
        ctx.set_source_rgba(*col)
        ctx.arc(CX, CY, r, 0, 2 * math.pi)
        ctx.stroke()

    # Glowing segmented orbital arcs
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for r, lw, a0, a1, col in (
        (292, 3.2, -55, 22, (0.20, 0.88, 0.98, 0.72)),
        (292, 2.8, 128, 204, (0.20, 0.83, 0.60, 0.64)),
        (356, 2.2, 20, 74, (0.58, 0.54, 0.98, 0.48)),
        (356, 2.0, 212, 260, (0.38, 0.78, 0.98, 0.45)),
        (428, 1.8, -110, -70, (0.22, 0.88, 0.96, 0.40)),
        (428, 1.8, 70, 110, (0.64, 0.46, 0.98, 0.36)),
    ):
        ctx.set_line_width(lw)
        ctx.set_source_rgba(*col)
        ctx.arc(CX, CY, r, math.radians(a0), math.radians(a1))
        ctx.stroke()

    # Fine radar tick marks on outer precision ring (r=428)
    ctx.set_line_width(1.2)
    for deg in range(0, 360, 5):
        ang = math.radians(deg)
        major = (deg % 30 == 0)
        r0 = 428 - (14 if major else 6)
        r1 = 428 + (4 if major else 0)
        ctx.set_source_rgba(0.45, 0.86, 1.0, 0.32 if major else 0.12)
        ctx.move_to(CX + math.cos(ang) * r0, CY + math.sin(ang) * r0)
        ctx.line_to(CX + math.cos(ang) * r1, CY + math.sin(ang) * r1)
        ctx.stroke()

    # Soft horizontal glass plaque directly behind the slogan for ultra-legible contrast
    plaque_w, plaque_h = 920, 300
    px, py = CX - plaque_w / 2.0, CY - plaque_h / 2.0
    plq = cairo.LinearGradient(px, py, px + plaque_w, py + plaque_h)
    plq.add_color_stop_rgba(0.0, 0.02, 0.05, 0.10, 0.0)
    plq.add_color_stop_rgba(0.18, 0.02, 0.05, 0.11, 0.42)
    plq.add_color_stop_rgba(0.50, 0.03, 0.07, 0.15, 0.56)
    plq.add_color_stop_rgba(0.82, 0.02, 0.05, 0.11, 0.42)
    plq.add_color_stop_rgba(1.0, 0.02, 0.05, 0.10, 0.0)
    ctx.set_source(plq)
    ctx.rectangle(px, py, plaque_w, plaque_h)
    ctx.fill()

    # Subtle top & bottom horizon hairlines framing the slogan plaque
    for hy in (py, py + plaque_h):
        hl = cairo.LinearGradient(px, hy, px + plaque_w, hy)
        hl.add_color_stop_rgba(0.0, 0.20, 0.82, 0.96, 0.0)
        hl.add_color_stop_rgba(0.5, 0.40, 0.90, 1.0, 0.34)
        hl.add_color_stop_rgba(1.0, 0.55, 0.42, 0.98, 0.0)
        ctx.set_line_width(1.2)
        ctx.set_source(hl)
        ctx.move_to(px, hy + 0.5)
        ctx.line_to(px + plaque_w, hy + 0.5)
        ctx.stroke()

    # 6. Top badge above slogan: small glowing emerald dot + "MEIZU  ·  MAINLINE  7.4"
    draw_centered_text(
        ctx,
        "MEIZU 16s PRO  ·  MAINLINE LINUX 7.4",
        "Noto Sans CJK SC Bold 13",
        CY - 112,
        letter_spacing_pt=4.5,
        rgba=(0.42, 0.88, 0.98, 0.88),
        glow=(0.12, 0.82, 0.96, 0.35, 2),
    )

    # 7. ICONIC CENTERPIECE: "追求源于热爱"
    draw_centered_text(
        ctx,
        "追求源于热爱",
        "Noto Sans CJK SC Bold 46",
        CY - 16,
        letter_spacing_pt=14.0,
        glow=(0.14, 0.84, 0.98, 0.72, 4),
        gradient=[
            (0.0, (1.00, 1.00, 1.00, 1.0)),
            (0.52, (0.88, 0.96, 1.00, 1.0)),
            (1.0, (0.42, 0.88, 0.98, 0.96)),
        ],
    )

    # Center laser divider with diamond core
    div_y = CY + 54
    div = cairo.LinearGradient(CX - 250, div_y, CX + 250, div_y)
    div.add_color_stop_rgba(0.0, 0.20, 0.82, 0.98, 0.0)
    div.add_color_stop_rgba(0.35, 0.20, 0.86, 0.98, 0.55)
    div.add_color_stop_rgba(0.50, 0.90, 0.98, 1.00, 0.95)
    div.add_color_stop_rgba(0.65, 0.56, 0.44, 0.98, 0.55)
    div.add_color_stop_rgba(1.0, 0.48, 0.28, 0.96, 0.0)
    ctx.set_line_width(1.6)
    ctx.set_source(div)
    ctx.move_to(CX - 250, div_y)
    ctx.line_to(CX + 250, div_y)
    ctx.stroke()

    ctx.set_source_rgba(0.90, 0.98, 1.0, 0.95)
    ctx.move_to(CX, div_y - 5.5)
    ctx.line_to(CX + 5.5, div_y)
    ctx.line_to(CX, div_y + 5.5)
    ctx.line_to(CX - 5.5, div_y)
    ctx.close_path()
    ctx.fill()

    # 8. Luxury English + Technical subtitles
    draw_centered_text(
        ctx,
        "PASSION  FUELS  PURSUIT",
        "Noto Sans CJK SC Regular 11",
        CY + 90,
        letter_spacing_pt=5.5,
        rgba=(0.82, 0.90, 0.98, 0.78),
    )
    draw_centered_text(
        ctx,
        f"SM8150-AC  ·  ARM64  ·  {VERSION}",
        "Noto Sans CJK SC Regular 10",
        CY + 126,
        letter_spacing_pt=2.5,
        rgba=(0.56, 0.66, 0.80, 0.68),
    )

    # 9. Corner optical framing ticks inside safe inner area
    ctx.set_line_width(1.6)
    ctx.set_source_rgba(0.32, 0.82, 0.96, 0.26)
    arm = 32
    for (fx, fy, sx, sy) in (
        (68, 134, 1, 1),
        (W - 68, 134, -1, 1),
        (68, 1996, 1, -1),
        (W - 68, 1996, -1, -1),
    ):
        ctx.move_to(fx, fy + sy * arm)
        ctx.line_to(fx, fy)
        ctx.line_to(fx + sx * arm, fy)
        ctx.stroke()

    # 10. Bottom hardware signature (strictly above dock at y=2122)
    draw_centered_text(
        ctx,
        f"BARE-METAL MAINLINE  |  10-FINGER MT  |  BY {AUTHOR}",
        "Noto Sans CJK SC Regular 9",
        1972,
        letter_spacing_pt=2.6,
        rgba=(0.58, 0.68, 0.82, 0.56),
    )

    # 11. Deterministic starfield micro-specks
    seed = 20270101
    for _ in range(135):
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        sx = (seed % (W - 40)) + 20
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        sy = (seed % (H - 360)) + 140
        if abs(sy - CY) < 110 and abs(sx - CX) < 380:
            continue  # keep slogan crystal-clean
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        sr = 0.7 + (seed % 16) * 0.11
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        sa = 0.14 + (seed % 48) * 0.011
        tone = seed % 3
        if tone == 0:
            ctx.set_source_rgba(0.66, 0.94, 1.0, sa)
        elif tone == 1:
            ctx.set_source_rgba(0.76, 0.68, 1.0, sa * 0.9)
        else:
            ctx.set_source_rgba(0.95, 0.98, 1.0, sa)
        ctx.arc(sx, sy, sr, 0, 2 * math.pi)
        ctx.fill()

    # 12. Pure OLED #000000 edge fade at very top/bottom for seamless rounded bezels
    top_fade = cairo.LinearGradient(0, 0, 0, 128)
    top_fade.add_color_stop_rgba(0.0, 0, 0, 0, 1.0)
    top_fade.add_color_stop_rgba(0.55, 0, 0, 0, 0.92)
    top_fade.add_color_stop_rgba(1.0, 0, 0, 0, 0.0)
    ctx.set_source(top_fade)
    ctx.rectangle(0, 0, W, 128)
    ctx.fill()

    bot_fade = cairo.LinearGradient(0, 2048, 0, H)
    bot_fade.add_color_stop_rgba(0.0, 0, 0, 0, 0.0)
    bot_fade.add_color_stop_rgba(0.42, 0, 0, 0, 0.92)
    bot_fade.add_color_stop_rgba(1.0, 0, 0, 0, 1.0)
    ctx.set_source(bot_fade)
    ctx.rectangle(0, 2048, W, H - 2048)
    ctx.fill()

    os.makedirs(os.path.dirname(OUT_PATH) or ".", exist_ok=True)
    surf.write_to_png(OUT_PATH)
    print(f"WALLPAPER_OK {OUT_PATH} {W}x{H}")


if __name__ == "__main__":
    main()
