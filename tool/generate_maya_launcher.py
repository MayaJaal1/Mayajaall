"""Generate the launcher artwork separately from in-app MayaJaal branding.

The adaptive layer is 108dp and the centered artwork fits within a 48dp
square, so even a circular 66dp safe zone retains the important artwork.
Legacy launchers get an opaque, padded icon. Android selects its own mask.
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android/app/src/main/res"
SOURCE = ROOT / "assets/icon/logo.png"
BACKGROUND = "#10242D"
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2,
             "xxhdpi": 3, "xxxhdpi": 4}


def artwork(source):
    im = Image.open(source).convert("RGBA")
    # Trim empty transparent margins but preserve the approved emblem itself.
    alpha = im.getchannel("A")
    box = alpha.point(lambda p: 255 if p >= 12 else 0).getbbox()
    if not box:
        raise ValueError("MayaJaal logo is empty")
    return im.crop(box)


def layer(mark, size, artwork_size, background):
    canvas = Image.new("RGBA", (size, size), background)
    fitted = mark.copy()
    fitted.thumbnail((artwork_size, artwork_size), Image.Resampling.LANCZOS)
    x, y = (size - fitted.width) // 2, (size - fitted.height) // 2
    canvas.alpha_composite(fitted, (x, y))
    return canvas


def save(image, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)


def write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def main():
    mark = artwork(SOURCE)
    for density, scale in DENSITIES.items():
        # Adaptive icons: the OS masks the central ~72dp, not all 108dp.
        adaptive = layer(mark, round(108 * scale), round(46 * scale),
                         (0, 0, 0, 0))
        save(adaptive, RES / f"drawable-{density}/maya_launcher_foreground.png")
        # Pre-Android 8 fallback, with a separate solid backdrop.
        legacy = layer(mark, round(48 * scale), round(33 * scale), BACKGROUND)
        save(legacy, RES / f"mipmap-{density}/ic_launcher.png")
    write(RES / "values/maya_launcher_colors.xml",
          '<?xml version="1.0" encoding="utf-8"?>\n'
          '<resources><color name="maya_launcher_background">'
          + BACKGROUND + '</color></resources>\n')
    write(RES / "mipmap-anydpi-v26/ic_launcher.xml",
          '<?xml version="1.0" encoding="utf-8"?>\n'
          '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
          '    <background android:drawable="@color/maya_launcher_background" />\n'
          '    <foreground android:drawable="@drawable/maya_launcher_foreground" />\n'
          '</adaptive-icon>\n')
    print("MayaJaal launcher icons: centered artwork, safe margins, opaque legacy background.")


if __name__ == "__main__":
    main()
