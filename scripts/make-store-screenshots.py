import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT = ROOT / "Rewrite/Fonts/Geist-SemiBold.ttf"

CANVAS = (1320, 2868)
CAPTION_TOP = 170
CAPTION_MAX_WIDTH = 1200
CAPTION_SIZE = 124
LINE_GAP = 20
GLOW = 46

SHOTS = ["sales", "power", "budget", "document", "offers", "calendar", "keyboard", "settings"]

CAPTIONS = {
    "en": {
        "sales": "Hard questions.\nClear answers.",
        "power": "A year of bills\nin one chart",
        "budget": "See where\nyour money goes",
        "document": "See the exact lines\nin your files",
        "offers": "Compare before\nyou decide",
        "calendar": "Your week\nat a glance",
        "keyboard": "Your style\nin any app",
        "settings": "Private.\nOn your iPhone.",
    },
    "es": {
        "sales": "Preguntas difíciles.\nRespuestas claras.",
        "power": "Un año de facturas\nen un gráfico",
        "budget": "Mira a dónde\nva tu dinero",
        "document": "Mira las frases\nexactas del archivo",
        "offers": "Compara antes\nde decidir",
        "calendar": "Tu semana\nde un vistazo",
        "keyboard": "Tu estilo\nen cualquier app",
        "settings": "Privado.\nEn tu iPhone.",
    },
}


def background():
    size = (CANVAS[0] * 2, CANVAS[1])
    ramp = Image.radial_gradient("L").resize(size).crop((CANVAS[0] // 2, 0, CANVAS[0] // 2 + CANVAS[0], CANVAS[1]))
    shades = ramp.point(lambda v: round(GLOW * max(0, 1 - v / 190) ** 1.4))
    return Image.merge("RGB", (shades, shades, shades))


def compose(render, caption):
    canvas = background()
    phone = render.convert("RGBA")
    if phone.size != CANVAS:
        phone = phone.resize(CANVAS, Image.LANCZOS)
    canvas.paste(phone, (0, 0), phone)
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(str(FONT), CAPTION_SIZE)
    if max(font.getlength(line) for line in caption.split("\n")) > CAPTION_MAX_WIDTH:
        sys.exit(f"The caption is too wide: {caption}")
    draw.multiline_text((CANVAS[0] / 2, CAPTION_TOP), caption, font=font, fill=(255, 255, 255), anchor="ma", align="center", spacing=LINE_GAP)
    return canvas


def main():
    if len(sys.argv) != 4 or sys.argv[2] not in CAPTIONS:
        print("Usage: make-store-screenshots.py <folder with 3D renders> <en|es> <output folder>")
        sys.exit(1)
    source, language, destination = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
    destination.mkdir(parents=True, exist_ok=True)
    for number, name in enumerate(SHOTS, start=1):
        image = compose(Image.open(source / f"{name}.png"), CAPTIONS[language][name])
        image.save(destination / f"{number:02d}-{name}.png", optimize=True)


if __name__ == "__main__":
    main()
