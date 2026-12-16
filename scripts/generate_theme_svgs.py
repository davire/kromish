#!/usr/bin/env python3
"""Generate ChromeOS Material You Light SVG assets for KDE Plasma 6."""

import os
import shutil

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
THEME = os.path.join(BASE, "plasma", "desktoptheme", "ChromeOS-Light")
THEME_DARK = os.path.join(BASE, "plasma", "desktoptheme", "ChromeOS-Dark")


def make_ninepatch_svg(
    out_path: str,
    radius: int,
    fill_hex: str,
    fill_alpha: float,
    border_hex: str,
    border_alpha: float,
    margin_x: int = 8,
    margin_y: int = 8,
    shadow_size: int = 12,
    include_thick: bool = False,
    bottom_radius: int = -1,
):
    """Create a Plasma 6 compatible 9-patch SVG with mask and shadow elements."""
    # Geometry:
    # We place the 9-patch box at (100, 100) with corner size C = max(radius, 4) and center size S = 40.
    r_top = radius
    r_bot = radius if bottom_radius < 0 else bottom_radius
    c = max(r_top, r_bot, 4)
    s = 40
    ox, oy = 100, 100

    def corner_path(cx, cy, qx, qy, r):
        # Quarter-circle corner inside a c x c box
        if r <= 0:
            return f"M {cx},{cy} h {c} v {c} h {-c} Z"
        # qx, qy indicate which quadrant: (-1,-1)=TL, (1,-1)=TR, (-1,1)=BL, (1,1)=BR
        if (qx, qy) == (-1, -1):
            return f"M {cx+c},{cy} A {c},{c} 0 0 0 {cx},{cy+c} L {cx+c},{cy+c} Z"
        if (qx, qy) == (1, -1):
            return f"M {cx},{cy} A {c},{c} 0 0 1 {cx+c},{cy+c} L {cx},{cy+c} Z"
        if (qx, qy) == (-1, 1):
            return f"M {cx},{cy} A {c},{c} 0 0 0 {cx+c},{cy+c} L {cx+c},{cy} Z"
        return f"M {cx+c},{cy} A {c},{c} 0 0 1 {cx},{cy+c} L {cx},{cy} Z"

    # Mask offset
    mx, my = ox + 200, oy
    # Shadow offset
    sx, sy = ox, oy + 200
    sh = shadow_size

    parts = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg xmlns="http://www.w3.org/2000/svg" width="600" height="600" viewBox="0 0 600 600">',
        f'  <rect id="hint-tile-center" x="10" y="10" width="8" height="8" fill="#ff00ff" opacity="0"/>',
        # Main 9-patch
        f'  <path id="topleft" d="{corner_path(ox, oy, -1, -1, r_top)}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <rect id="top" x="{ox+c}" y="{oy}" width="{s}" height="{c}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <path id="topright" d="{corner_path(ox+c+s, oy, 1, -1, r_top)}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <rect id="left" x="{ox}" y="{oy+c}" width="{c}" height="{s}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <rect id="center" x="{ox+c}" y="{oy+c}" width="{s}" height="{s}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <rect id="right" x="{ox+c+s}" y="{oy+c}" width="{c}" height="{s}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <path id="bottomleft" d="{corner_path(ox, oy+c+s, -1, 1, r_bot)}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <rect id="bottom" x="{ox+c}" y="{oy+c+s}" width="{s}" height="{c}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        f'  <path id="bottomright" d="{corner_path(ox+c+s, oy+c+s, 1, 1, r_bot)}" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
        # Subtle top edge highlight for ChromeOS frosted glass look
        f'  <rect x="{ox+c}" y="{oy}" width="{s}" height="1" fill="{border_hex}" fill-opacity="{border_alpha}"/>',
        # Margins
        f'  <rect id="hint-top-margin" x="{ox+c+10}" y="{oy}" width="4" height="{margin_y}" fill="#00ff00" opacity="0"/>',
        f'  <rect id="hint-bottom-margin" x="{ox+c+10}" y="{oy+2*c+s-margin_y}" width="4" height="{margin_y}" fill="#00ff00" opacity="0"/>',
        f'  <rect id="hint-left-margin" x="{ox}" y="{oy+c+10}" width="{margin_x}" height="4" fill="#00ff00" opacity="0"/>',
        f'  <rect id="hint-right-margin" x="{ox+2*c+s-margin_x}" y="{oy+c+10}" width="{margin_x}" height="4" fill="#00ff00" opacity="0"/>',
        # Mask 9-patch (for KWin blur)
        f'  <path id="mask-topleft" d="{corner_path(mx, my, -1, -1, r_top)}" fill="#000000"/>',
        f'  <rect id="mask-top" x="{mx+c}" y="{my}" width="{s}" height="{c}" fill="#000000"/>',
        f'  <path id="mask-topright" d="{corner_path(mx+c+s, my, 1, -1, r_top)}" fill="#000000"/>',
        f'  <rect id="mask-left" x="{mx}" y="{my+c}" width="{c}" height="{s}" fill="#000000"/>',
        f'  <rect id="mask-center" x="{mx+c}" y="{my+c}" width="{s}" height="{s}" fill="#000000"/>',
        f'  <rect id="mask-right" x="{mx+c+s}" y="{my+c}" width="{c}" height="{s}" fill="#000000"/>',
        f'  <path id="mask-bottomleft" d="{corner_path(mx, my+c+s, -1, 1, r_bot)}" fill="#000000"/>',
        f'  <rect id="mask-bottom" x="{mx+c}" y="{my+c+s}" width="{s}" height="{c}" fill="#000000"/>',
        f'  <path id="mask-bottomright" d="{corner_path(mx+c+s, my+c+s, 1, 1, r_bot)}" fill="#000000"/>',
        # Shadow 9-patch (clean transparent padding so 24px rounded corners stay crisp)
        f'  <rect id="shadow-topleft" x="{sx}" y="{sy}" width="{sh}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-top" x="{sx+sh}" y="{sy}" width="{s}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-topright" x="{sx+sh+s}" y="{sy}" width="{sh}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-left" x="{sx}" y="{sy+sh}" width="{sh}" height="{s}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-center" x="{sx+sh}" y="{sy+sh}" width="{s}" height="{s}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-right" x="{sx+sh+s}" y="{sy+sh}" width="{sh}" height="{s}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-bottomleft" x="{sx}" y="{sy+sh+s}" width="{sh}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-bottom" x="{sx+sh}" y="{sy+sh+s}" width="{s}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-bottomright" x="{sx+sh+s}" y="{sy+sh+s}" width="{sh}" height="{sh}" fill="#000000" fill-opacity="0.0"/>',
        f'  <rect id="shadow-hint-top-margin" x="{sx+sh+10}" y="{sy}" width="4" height="{sh}" fill="#00ff00" opacity="0"/>',
        f'  <rect id="shadow-hint-bottom-margin" x="{sx+sh+10}" y="{sy+sh+s}" width="4" height="{sh}" fill="#00ff00" opacity="0"/>',
        f'  <rect id="shadow-hint-left-margin" x="{sx}" y="{sy+sh+10}" width="{sh}" height="4" fill="#00ff00" opacity="0"/>',
        f'  <rect id="shadow-hint-right-margin" x="{sx+sh+s}" y="{sy+sh+10}" width="{sh}" height="4" fill="#00ff00" opacity="0"/>',
    ]

    if include_thick:
        parts.extend([
            f'  <rect id="thick-center" x="10" y="30" width="10" height="10" fill="{fill_hex}" fill-opacity="{fill_alpha}"/>',
            f'  <rect id="thick-hint-top-margin" x="10" y="30" width="4" height="4" fill="#00ff00" opacity="0"/>',
            f'  <rect id="thick-hint-bottom-margin" x="10" y="36" width="4" height="4" fill="#00ff00" opacity="0"/>',
            f'  <rect id="thick-hint-left-margin" x="10" y="30" width="4" height="4" fill="#00ff00" opacity="0"/>',
            f'  <rect id="thick-hint-right-margin" x="16" y="30" width="4" height="4" fill="#00ff00" opacity="0"/>',
        ])

    parts.append("</svg>")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))


def make_tasks_svg(out_path: str):
    """Create ChromeOS Shelf task indicator SVG (rounded quarter-corners + single centered bottom indicator)."""
    prefixes = ["normal", "hover", "focus", "minimized", "attention"]
    dirs = ["", "south-", "north-", "east-", "west-"]
    parts = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg xmlns="http://www.w3.org/2000/svg" width="900" height="900" viewBox="0 0 900 900">',
        '  <rect id="hint-stretch-borders" x="2" y="2" width="4" height="4" fill="#00ff00" opacity="0"/>',
    ]

    def qcorner(cx, cy, qx, qy, c):
        if (qx, qy) == (-1, -1):
            return f"M {cx+c},{cy} A {c},{c} 0 0 0 {cx},{cy+c} L {cx+c},{cy+c} Z"
        if (qx, qy) == (1, -1):
            return f"M {cx},{cy} A {c},{c} 0 0 1 {cx+c},{cy+c} L {cx},{cy+c} Z"
        if (qx, qy) == (-1, 1):
            return f"M {cx},{cy} A {c},{c} 0 0 0 {cx+c},{cy+c} L {cx+c},{cy} Z"
        return f"M {cx+c},{cy} A {c},{c} 0 0 1 {cx},{cy+c} L {cx},{cy} Z"

    y = 20
    for d in dirs:
        x = 20
        for p in prefixes:
            pid = f"{d}{p}"
            bg_alpha = 0.0
            dot = False
            dot_color = "#5F6368"
            dot_w = 8
            if p == "normal":
                bg_alpha = 0.0
                dot = True
                dot_color = "#5F6368"
                dot_w = 6
            elif p == "hover":
                bg_alpha = 0.08
                dot = False
            elif p == "focus":
                bg_alpha = 0.0
                dot = True
                dot_color = "#1F1F1F"
                dot_w = 14
            elif p == "minimized":
                bg_alpha = 0.0
                dot = True
                dot_color = "#9AA0A6"
                dot_w = 6
            elif p == "attention":
                bg_alpha = 0.16
                dot = True
                dot_color = "#0B57D0"
                dot_w = 12

            c = 4
            s_w = 40
            # White circular icon backdrop with subtle drop shadow
            parts.extend([
                f'  <path id="{pid}-topleft" d="{qcorner(x, y, -1, -1, c)}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <rect id="{pid}-top" x="{x+c}" y="{y}" width="{s_w}" height="{c}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <path id="{pid}-topright" d="{qcorner(x+c+s_w, y, 1, -1, c)}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <rect id="{pid}-left" x="{x}" y="{y+c}" width="{c}" height="{s_w}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <g id="{pid}-center">',
                f'    <rect x="{x+c}" y="{y+c}" width="{s_w}" height="{s_w}" fill="#1F1F1F" fill-opacity="0"/>',
                f'    <circle cx="{x+c+s_w//2}" cy="{y+c+s_w//2+1}" r="18" fill="#000000" fill-opacity="0.10"/>',
                f'    <circle cx="{x+c+s_w//2}" cy="{y+c+s_w//2}" r="17.5" fill="#FFFFFF" fill-opacity="{0.95 if p == "hover" or p == "focus" else 0.85}"/>',
                f'  </g>',
                f'  <rect id="{pid}-right" x="{x+c+s_w}" y="{y+c}" width="{c}" height="{s_w}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <path id="{pid}-bottomleft" d="{qcorner(x, y+c+s_w, -1, 1, c)}" fill="#1F1F1F" fill-opacity="0"/>',
                f'  <g id="{pid}-bottom">',
                f'    <rect x="{x+c}" y="{y+c+s_w}" width="{s_w}" height="{c}" fill="#1F1F1F" fill-opacity="0"/>',
            ])
            if dot:
                dx = x + c + (s_w - dot_w) // 2
                parts.append(f'    <rect x="{dx}" y="{y+c+s_w+c-3}" width="{dot_w}" height="3" rx="1.5" fill="{dot_color}"/>')
            parts.extend([
                '  </g>',
                f'  <path id="{pid}-bottomright" d="{qcorner(x+c+s_w, y+c+s_w, 1, 1, c)}" fill="#1F1F1F" fill-opacity="0"/>',
            ])
            x += 64
        y += 64

    parts.extend([
        '  <rect id="hint-top-margin" x="10" y="10" width="4" height="8" fill="#00ff00" opacity="0"/>',
        '  <rect id="hint-bottom-margin" x="10" y="18" width="4" height="9" fill="#00ff00" opacity="0"/>',
        '  <rect id="hint-left-margin" x="10" y="10" width="8" height="4" fill="#00ff00" opacity="0"/>',
        '  <rect id="hint-right-margin" x="18" y="10" width="8" height="4" fill="#00ff00" opacity="0"/>',
        '</svg>',
    ])
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))


if __name__ == "__main__":
    # 1. ChromeOS Shelf (panel-background.svg) - floating 16px rounded corners
    make_ninepatch_svg(
        os.path.join(THEME, "widgets", "panel-background.svg"),
        radius=16,
        bottom_radius=16,
        fill_hex="#EFF3F8",
        fill_alpha=0.92,
        border_hex="#FFFFFF",
        border_alpha=0.75,
        margin_x=8,
        margin_y=3,
        shadow_size=8,
        include_thick=False,
    )
    # 2. ChromeOS Rounded Popups & Context Menus (dialogs/background.svg)
    make_ninepatch_svg(
        os.path.join(THEME, "dialogs", "background.svg"),
        radius=24,
        fill_hex="#F0F4F9",
        fill_alpha=0.95,
        border_hex="#FFFFFF",
        border_alpha=0.80,
        margin_x=10,
        margin_y=10,
        shadow_size=14,
        include_thick=False,
    )
    # 3. ChromeOS Shelf Task Indicators (widgets/tasks.svg)
    make_tasks_svg(os.path.join(THEME, "widgets", "tasks.svg"))
    # Copy colors
    shutil.copyfile(
        os.path.join(BASE, "color-schemes", "ChromeOSLight.colors"),
        os.path.join(THEME, "colors"),
    )

    # Generate ChromeOS-Dark SVGs
    make_ninepatch_svg(
        os.path.join(THEME_DARK, "widgets", "panel-background.svg"),
        radius=16,
        bottom_radius=16,
        fill_hex="#1E1F22",
        fill_alpha=0.92,
        border_hex="#3C4043",
        border_alpha=0.65,
        margin_x=8,
        margin_y=3,
        shadow_size=8,
        include_thick=False,
    )
    make_ninepatch_svg(
        os.path.join(THEME_DARK, "dialogs", "background.svg"),
        radius=24,
        fill_hex="#202124",
        fill_alpha=0.96,
        border_hex="#3C4043",
        border_alpha=0.75,
        margin_x=10,
        margin_y=10,
        shadow_size=14,
        include_thick=False,
    )
    make_tasks_svg(os.path.join(THEME_DARK, "widgets", "tasks.svg"))
    shutil.copyfile(
        os.path.join(BASE, "color-schemes", "ChromeOSDark.colors"),
        os.path.join(THEME_DARK, "colors"),
    )
    print("Generated ChromeOS-Light and ChromeOS-Dark theme SVGs successfully.")
