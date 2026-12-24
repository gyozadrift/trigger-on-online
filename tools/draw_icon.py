# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Draw the game's icon, the cube of its opening over the dark of its title: python tools/draw_icon.py [--preview <png>].

Writes client/startup/game_icon.ico. The export puts it into the .exe (export_presets.cfg) and the game gives it to its
window (project.godot, windows_native_icon). Needs Pillow and numpy; the build only copies the file."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)
FINE = 8                                        # Samples a pixel, each way.
TURN, TILT = 0.785, 0.50                        # An even corner view, which still reads as a cube at 16 px.
DARK, NIGHT = (0.027, 0.047, 0.082), (0.050, 0.120, 0.165)     # The opening's background, and its horizon.
MINT = np.array([0.471, 0.914, 0.745])          # shell/ui.gd MINT.
TOP, LEFT, RIGHT = (0.985, 0.992, 0.975), (0.700, 0.800, 0.830), (0.400, 0.535, 0.600)


def segment(x, y, a, b):
    """Each sample's distance to the segment from a to b."""
    ax, ay, dx, dy = a[0], a[1], b[0] - a[0], b[1] - a[1]
    t = np.clip(((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy), 0, 1)
    return np.hypot(x - ax - t * dx, y - ay - t * dy)


def inside(x, y, points):
    result = np.ones_like(x, bool)
    for a, b in zip(points, points[1:] + points[:1]):
        result &= (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]) >= 0
    return result


def draw(size):
    small = size <= 32
    n = size * FINE
    at = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(at, -at)                 # Up is positive.
    # The tile: rounded, a little margin, darker at the top.
    half, corner = (1.0, 0.36) if small else (0.955, 0.40)
    qx, qy = np.abs(x) - half + corner, np.abs(y) - half + corner
    tile = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - corner <= 0
    fade = np.clip((0.55 - y) / 1.5, 0, 1)[..., None]
    color = np.array(DARK) * (1 - fade) + np.array(NIGHT) * fade
    # The cube seen from above one edge.
    h = 0.50 if small else 0.435
    s, c, st, ct = np.sin(TURN), np.cos(TURN), np.sin(TILT), np.cos(TILT)

    def seen(i, j, k):
        return h * (c * i - s * k), h * (-s * st * i + ct * j - c * st * k) + 0.01

    near, up = seen(1, 1, 1), seen(1, 1, -1)
    if near[1] > up[1]:
        raise ValueError("The near corner is below the far one")
    left, right, far = seen(-1, 1, 1), seen(1, 1, -1), seen(-1, 1, -1)
    low, low_left, low_right = seen(1, -1, 1), seen(-1, -1, 1), seen(1, -1, -1)
    faces = (([left, near, right, far], TOP), ([left, low_left, low, near], LEFT), ([near, low, low_right, right], RIGHT))
    outline = [far, left, low_left, low, low_right, right]
    solid = np.zeros_like(tile)
    edge = np.min([segment(x, y, a, b) for a, b in zip(outline, outline[1:] + outline[:1])], axis=0)
    for points, _ in faces:
        solid |= inside(x, y, points)
    glow = (0.50 * np.exp(-edge * 15) + (0.0 if small else 0.40) * np.exp(-edge * 4.5))[..., None]
    color = np.where(solid[..., None], color, color * (1 - glow) + MINT * glow)
    for points, shade in faces:
        color = np.where(inside(x, y, points)[..., None], np.array(shade), color)
    # The three edges that meet at the near corner carry the light.
    width = 0.060 if small else 0.030
    crease = np.min([segment(x, y, near, end) for end in (left, right, low)], axis=0)
    lit = ((crease < width) & solid)[..., None]
    color = np.where(lit, MINT, color)
    if not small:
        halo = (0.55 * np.exp(-np.maximum(crease - width, 0) * 22) * solid)[..., None]
        color = np.where(lit, color, color * (1 - halo) + MINT * halo)
    # Average the samples with the tile's coverage, so that its rim takes no color from outside.
    alpha = tile.reshape(size, FINE, size, FINE).mean(axis=(1, 3))
    summed = (color * tile[..., None]).reshape(size, FINE, size, FINE, 3).mean(axis=(1, 3))
    pixels = np.dstack([summed / np.maximum(alpha, 1e-6)[..., None], alpha])
    return Image.fromarray(np.round(np.clip(pixels, 0, 1) * 255).astype(np.uint8), "RGBA")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", type=Path, help="Also save every size side by side, on light and dark.")
    options = parser.parse_args()
    images = [draw(size) for size in SIZES]
    images[-1].save(Path(__file__).parents[1] / "client/startup/game_icon.ico", format="ICO", append_images=images[:-1],
                    sizes=[(size, size) for size in SIZES])
    if options.preview:
        shown = [(images[-1], 1), (images[5], 1), (images[3], 1), (images[2], 1), (images[0], 1), (images[0], 8), (images[3], 4)]
        width = sum(image.width * times + 24 for image, times in shown) + 24
        sheet = Image.new("RGB", (width, 2 * 304), (243, 243, 243))
        sheet.paste((32, 32, 32), (0, 304, width, 608))
        for row in range(2):
            left = 24
            for image, times in shown:
                big = image.resize((image.width * times,) * 2, Image.NEAREST)
                sheet.paste(big, (left, row * 304 + (304 - big.height) // 2), big)
                left += big.width + 24
        sheet.save(options.preview)
