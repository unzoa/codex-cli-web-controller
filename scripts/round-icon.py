#!/usr/bin/env python3
"""把方形源图标裁成带透明边距和阴影的 macOS 圆角 App 图标。"""

from pathlib import Path
import sys

from PIL import Image
from PIL import ImageDraw
from PIL import ImageFilter


def rounded_icon(source: Path, target: Path, size: int = 1024) -> None:
    src = Image.open(source).convert("RGBA")

    # 非正方形源图先居中裁成正方形，避免缩放变形。
    width, height = src.size
    side = min(width, height)
    if width != height:
        left = (width - side) // 2
        top = (height - side) // 2
        src = src.crop((left, top, left + side, top + side))

    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shape_size = round(size * 0.82)
    offset = (size - shape_size) // 2
    radius = round(shape_size * 0.225)

    # 4 倍超采样绘制圆角遮罩，缩放后边缘更平滑。
    scale = 4
    mask = Image.new("L", (shape_size * scale, shape_size * scale), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle(
        (0, 0, shape_size * scale - 1, shape_size * scale - 1),
        radius=radius * scale,
        fill=255,
    )
    mask = mask.resize((shape_size, shape_size), Image.Resampling.LANCZOS)

    # 轻微阴影让图标在 Dock 和 Finder 中更接近 macOS 原生图标。
    shadow_mask = Image.new("L", (size, size), 0)
    shadow_mask.paste(mask, (offset, offset + round(size * 0.018)))
    shadow_mask = shadow_mask.filter(ImageFilter.GaussianBlur(round(size * 0.025)))
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow.putalpha(shadow_mask.point(lambda value: int(value * 0.28)))
    canvas.alpha_composite(shadow)

    icon = src.resize((shape_size, shape_size), Image.Resampling.LANCZOS)
    icon.putalpha(mask)
    canvas.alpha_composite(icon, (offset, offset))
    canvas.save(target, "PNG")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: round-icon.py <source.png> <target.png>")
    rounded_icon(Path(sys.argv[1]), Path(sys.argv[2]))
