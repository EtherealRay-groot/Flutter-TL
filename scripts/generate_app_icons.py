#!/usr/bin/env python3
"""从 assets/icon/app_icon_source.jpg 生成 Android / iOS 全套应用图标。

源图是一张 1254x1254、浅灰底上的蓝紫渐变圆角方块（蓝牙 + 温度计 + 湿度水滴 + 无线）。
脚本会裁掉灰底、去四角白边，并按平台规则输出：

  android/app/src/main/res/mipmap-*/ic_launcher.png             传统图标（API < 26）：圆角方块，四角透明
  android/app/src/main/res/mipmap-*/ic_launcher_foreground.png  自适应图标前景（108dp，图形居中缩小）
  android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml     自适应图标声明（API 26+）
  android/app/src/main/res/values/ic_launcher_background.xml     自适应图标背景色
  ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png   去掉 alpha 通道的 iOS 图标
  assets/icon/app_icon_512.png                                   应用商店用 512px 图标

用法（需要 Pillow + numpy，任意 Python 3 解释器）：
    python scripts/generate_app_icons.py
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets/icon/app_icon_source.jpg"
RES = ROOT / "android/app/src/main/res"
IOS_SET = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"

BG = np.array([253.0, 253.0, 253.0])  # 源图外围的浅灰底
BG_TOLERANCE = 30.0                    # 与灰底的通道差阈值
CORNER_RATIO = 0.2176                  # 圆角半径 / 边长，实测源图约 225/1034
EDGE_CROP = 3                          # 裁掉源图边缘的抗锯齿光晕
MASTER = 1024                          # 母版尺寸

# 传统图标边长（dp = 48 的倍数）
LEGACY_SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
# 自适应图标前景：108dp 画布
FOREGROUND_SIZES = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
FOREGROUND_TILE_DP = 62  # 源图方块在 108dp 画布里的边长，保证图形落在圆形安全区内

# iOS AppIcon.appiconset 中的全部尺寸（像素）
IOS_SIZES = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}


def detect_tile_box(image: Image.Image) -> tuple[int, int, int, int]:
    """找出蓝紫色方块的外接矩形（剔除灰色底与 JPEG 噪点）。"""
    arr = np.asarray(image).astype(np.float32)
    near_bg = np.abs(arr - BG).max(axis=2) < BG_TOLERANCE
    solid = ~near_bg
    rows = np.where(solid.sum(axis=1) > 20)[0]
    cols = np.where(solid.sum(axis=0) > 20)[0]
    return int(cols[0]), int(rows[0]), int(cols[-1]), int(rows[-1])


def rounded_alpha(size: int, radius: float, supersample: int = 4, inset: int = 0) -> Image.Image:
    """4 倍超采样绘制圆角矩形蒙版，缩回目标尺寸后自带抗锯齿。inset 为向内收缩的像素。"""
    canvas = size * supersample
    pad = inset * supersample
    big = Image.new("L", (canvas, canvas), 0)
    ImageDraw.Draw(big).rounded_rectangle(
        (pad, pad, canvas - 1 - pad, canvas - 1 - pad),
        radius=radius * supersample,
        fill=255,
    )
    return big.resize((size, size), Image.LANCZOS)


def inpaint_corners(rgb: Image.Image, alpha: Image.Image, seed_alpha: Image.Image) -> Image.Image:
    """把圆角外（源图里是白底）的区域用最近的边缘色补满，得到不透明的方形母版。

    扩散种子用向内收了几个像素的蒙版，否则圆角边缘那圈抗锯齿白像素会被当成已知色，
    补出来的四角会发白发灰。
    """
    arr = np.asarray(rgb).astype(np.float32)
    outside = np.asarray(alpha) < 128
    if not outside.any():
        return rgb

    # 一圈圈向内推进，每个未知像素取已填邻点的均值（等于沿边界法线方向延展颜色）。
    # 位移用边缘复制做填充，避免 np.roll 在对角处绕回把另一侧的白底带过来。
    filled = np.asarray(seed_alpha) >= 128
    while not filled.all():
        p_arr = np.pad(arr, ((1, 1), (1, 1), (0, 0)), mode="edge")
        p_ok = np.pad(filled, 1, mode="edge").astype(np.float32)
        acc = np.zeros_like(arr)
        cnt = np.zeros(arr.shape[:2], np.float32)
        for ys, xs in ((slice(0, -2), slice(1, -1)), (slice(2, None), slice(1, -1)),
                       (slice(1, -1), slice(0, -2)), (slice(1, -1), slice(2, None))):
            ok = p_ok[ys, xs][..., None]
            acc += p_arr[ys, xs] * ok
            cnt += p_ok[ys, xs]
        step = (~filled) & (cnt > 0)
        arr[step] = acc[step] / cnt[step][:, None]
        filled |= step

    # 只对补出来的四角做模糊，抹平推进产生的条纹；图标本体保持原样。
    smooth = np.asarray(
        Image.fromarray(arr.astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(24))
    ).astype(np.float32)
    arr[outside] = smooth[outside]
    return Image.fromarray(np.clip(arr, 0, 255).round().astype(np.uint8), "RGB")


def build_masters() -> tuple[Image.Image, Image.Image]:
    """返回 (传统图标用 RGBA 母版, 不透明 RGB 母版)。"""
    src = Image.open(SOURCE).convert("RGB")
    x0, y0, x1, y1 = detect_tile_box(src)
    # 向内收 3px 去掉源图边缘的抗锯齿/压缩光晕，否则缩放后会出现一圈浅色描边。
    x0, y0, x1, y1 = x0 + EDGE_CROP, y0 + EDGE_CROP, x1 - EDGE_CROP, y1 - EDGE_CROP
    tile = src.crop((x0, y0, x1 + 1, y1 + 1)).resize((MASTER, MASTER), Image.LANCZOS)

    radius = CORNER_RATIO * MASTER
    alpha = rounded_alpha(MASTER, radius)
    seed = rounded_alpha(MASTER, radius - 4, inset=4)
    opaque = inpaint_corners(tile, alpha, seed)

    legacy = opaque.convert("RGBA")
    legacy.putalpha(alpha)
    return legacy, opaque


def average_edge_color(rgb: Image.Image) -> tuple[int, int, int]:
    """取圆角内侧一圈（避开抗锯齿边）的中位色，作为自适应图标的背景兜底色。"""
    arr = np.asarray(rgb).astype(np.float32)
    radius = CORNER_RATIO * MASTER
    outer = np.asarray(rounded_alpha(MASTER, radius - 8, inset=8)).astype(np.float32) / 255.0
    inner = np.asarray(rounded_alpha(MASTER, radius - 32, inset=32)).astype(np.float32) / 255.0
    ring = (outer - inner) > 0.5
    return tuple(int(v) for v in np.median(arr[ring], axis=0).round())


def build_foreground(master: Image.Image) -> Image.Image:
    """108dp 画布：源图方块居中缩到 62dp，四周用边缘颜色平滑补齐，避免启动器裁剪时露边。"""
    canvas_px = 1080                      # 10x 108dp
    tile_px = round(FOREGROUND_TILE_DP * 10)
    pad = (canvas_px - tile_px) // 2

    tile = master.resize((tile_px, tile_px), Image.LANCZOS)
    edge_padded = np.pad(
        np.asarray(tile), ((pad, canvas_px - tile_px - pad),) * 2 + ((0, 0),), mode="edge"
    )
    # 外围：把边缘色大半径模糊成柔和渐变，启动器做视差/裁剪时不会露出硬边
    ring = np.asarray(
        Image.fromarray(edge_padded, "RGB").filter(ImageFilter.GaussianBlur(40))
    ).astype(np.float32)

    # 方块四边做羽化，保证和外围无缝衔接
    coords = np.arange(tile_px, dtype=np.float32)
    edge = np.minimum(coords, coords[::-1])
    feather = np.clip(edge / 20.0, 0.0, 1.0)
    feather = np.minimum(feather[:, None], feather[None, :])[..., None]

    canvas = ring.copy()
    region = ring[pad:pad + tile_px, pad:pad + tile_px]
    canvas[pad:pad + tile_px, pad:pad + tile_px] = (
        np.asarray(tile).astype(np.float32) * feather + region * (1.0 - feather)
    )

    return Image.fromarray(np.clip(canvas, 0, 255).round().astype(np.uint8), "RGB")


def main() -> None:
    legacy, opaque = build_masters()

    # ——— Android 传统图标（API < 26）———
    for folder, size in LEGACY_SIZES.items():
        out = RES / f"mipmap-{folder}" / "ic_launcher.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        legacy.resize((size, size), Image.LANCZOS).save(out, "PNG", optimize=True)
        print(f"  {out.relative_to(ROOT)}  {size}x{size}")

    # ——— Android 自适应图标前景（API 26+）———
    foreground = build_foreground(opaque)
    for folder, size in FOREGROUND_SIZES.items():
        out = RES / f"mipmap-{folder}" / "ic_launcher_foreground.png"
        foreground.resize((size, size), Image.LANCZOS).save(out, "PNG", optimize=True)
        print(f"  {out.relative_to(ROOT)}  {size}x{size}")

    adaptive_xml = RES / "mipmap-anydpi-v26" / "ic_launcher.xml"
    adaptive_xml.parent.mkdir(parents=True, exist_ok=True)
    adaptive_xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- 自适应图标：背景为纯色兜底，前景已铺满 108dp 画布。 -->\n"
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    print(f"  {adaptive_xml.relative_to(ROOT)}")

    r, g, b = average_edge_color(opaque)
    bg_xml = RES / "values" / "ic_launcher_background.xml"
    bg_xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        "    <!-- 自适应图标背景色：取自图标主色，仅在前景图层未覆盖处显示。 -->\n"
        f'    <color name="ic_launcher_background">#{r:02X}{g:02X}{b:02X}</color>\n'
        "</resources>\n",
        encoding="utf-8",
    )
    print(f"  {bg_xml.relative_to(ROOT)}  (#{r:02X}{g:02X}{b:02X})")

    # ——— iOS：App Store 要求图标不含 alpha 通道 ———
    for name, size in IOS_SIZES.items():
        out = IOS_SET / name
        opaque.resize((size, size), Image.LANCZOS).save(out, "PNG", optimize=True)
        print(f"  {out.relative_to(ROOT)}  {size}x{size}")

    # ——— 应用商店 / 文档用 ———
    store = ROOT / "assets/icon/app_icon_512.png"
    opaque.resize((512, 512), Image.LANCZOS).save(store, "PNG", optimize=True)
    print(f"  {store.relative_to(ROOT)}  512x512")


if __name__ == "__main__":
    main()
