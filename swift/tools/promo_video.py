"""Promo videos (1080x1920, 30 fps, ~17 s) in the posters' navy-to-blue, from the App Store screenshots.

    python3 swift/tools/promo_video.py en|el out.mp4
"""
import math, os, subprocess, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
LANG, OUT = sys.argv[1], sys.argv[2]
W, H, FPS = 1080, 1920, 30
FONT = "/System/Library/Fonts/SFNS.ttf"
TOP, BOT = (6, 18, 48), (16, 58, 140)
ACCENT = (110, 175, 255)

T = {
    "en": dict(
        intro=("Athens transport,", "live."),
        scenes=[("1-nearby", "Every bus", "near you."), ("2-stop", "Real", "arrival times."),
                ("3-line", "Your bus,", "live on the map."), ("4-route", "Every stop", "on the route."),
                ("5-timetable", "Full", "timetables."), ("6-metro", "Metro and tram,", "too."),
                ("7-trip", "Plan", "any trip.")],
        cta="Coming soon to the App Store", sub="Free · English and Greek"),
    "el": dict(
        intro=("Οι συγκοινωνίες της Αθήνας,", "ζωντανά."),
        scenes=[("1-nearby", "Κάθε λεωφορείο", "κοντά σου."), ("2-stop", "Πραγματικοί", "χρόνοι άφιξης."),
                ("3-line", "Το λεωφορείο σου,", "ζωντανά στον χάρτη."), ("4-route", "Όλες οι στάσεις", "της γραμμής."),
                ("5-timetable", "Πλήρη", "δρομολόγια."), ("6-metro", "Μετρό και τραμ,", "επίσης."),
                ("7-trip", "Σχεδίασε", "κάθε διαδρομή.")],
        cta="Σύντομα στο App Store", sub="Δωρεάν · Ελληνικά και Αγγλικά"),
}[LANG]

def font(size, weight="Bold"):
    f = ImageFont.truetype(FONT, size)
    try: f.set_variation_by_name(weight)
    except Exception: pass
    return f

def ease(t): t = max(0.0, min(1.0, t)); return 1 - (1 - t) ** 3
def inout(t): t = max(0.0, min(1.0, t)); return t * t * (3 - 2 * t)

# background: the posters' gradient and glow
bg = Image.new("RGB", (W, H)); bp = bg.load()
for y in range(H):
    c = tuple(int(TOP[i] + (BOT[i] - TOP[i]) * y / H) for i in range(3))
    for x in range(W): bp[x, y] = c
bg = bg.convert("RGBA")
glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse((140, 620, 940, 1600), fill=(60, 140, 255, 110))
bg = Image.alpha_composite(bg, glow.filter(ImageFilter.GaussianBlur(180)))

# the phone: frame + shadow drawn once, screens pasted in
PW = 560; PH = int(2868 * PW / 1320); R, BEZ = 84, 16
FW, FH = PW + 2 * BEZ, PH + 2 * BEZ
FX, FY = (W - FW) // 2, 560
phone = Image.new("RGBA", (W, H + 400), (0, 0, 0, 0))
sh = Image.new("RGBA", phone.size, (0, 0, 0, 0))
ImageDraw.Draw(sh).rounded_rectangle((FX, FY + 30, FX + FW, FY + FH + 30), R + BEZ, fill=(0, 0, 0, 200))
phone = Image.alpha_composite(phone, sh.filter(ImageFilter.GaussianBlur(34)))
pd = ImageDraw.Draw(phone)
pd.rounded_rectangle((FX, FY, FX + FW, FY + FH), R + BEZ, fill=(28, 30, 36))
pd.rounded_rectangle((FX + 2, FY + 2, FX + FW - 2, FY + FH - 2), R + BEZ - 2, outline=(70, 74, 84), width=2)
MASK = Image.new("L", (PW, PH), 0); ImageDraw.Draw(MASK).rounded_rectangle((0, 0, PW - 1, PH - 1), R, fill=255)
shots = [Image.open(f"{ROOT}/swift/AppStore/screenshots/{LANG}/{s[0]}.png").convert("RGBA").resize((PW, PH), Image.LANCZOS)
         for s in T["scenes"]]

# fade the bottom of the phone into the dark
fade = Image.new("RGBA", (W, H), (0, 0, 0, 0)); fp = fade.load()
for y in range(1500, H):
    a = min(255, int((y - 1500) / 300 * 255))
    c = tuple(int(TOP[i] + (BOT[i] - TOP[i]) * y / H) for i in range(3))
    for x in range(W): fp[x, y] = (*c, a)

icon = Image.open(f"{ROOT}/docs/icon.png").convert("RGBA")
def rounded_icon(s):
    i = icon.resize((s, s), Image.LANCZOS); m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, s - 1, s - 1), int(s * .23), fill=255); i.putalpha(m); return i

def text_layer(lines, y0, alpha, dy=0, size=76):
    """Centred lines (white, then accent) on a transparent layer."""
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(layer)
    f = font(size)
    for i, (txt, col) in enumerate(lines):
        while d.textlength(txt, font=f) > W - 100: f = font(f.size - 2)
    for i, (txt, col) in enumerate(lines):
        d.text(((W - d.textlength(txt, font=f)) / 2, y0 + dy + i * (size + 14)), txt, font=f, fill=(*col, int(255 * alpha)))
    return layer

INTRO, SCENE, OUTRO, SLIDE = 2.0, 1.8, 2.6, 0.4
N = len(T["scenes"])
TOTAL = INTRO + N * SCENE + OUTRO

def screen_at(t):
    """The phone's screen at time t: screenshots slide in from the right."""
    st = t - INTRO
    k = max(0, min(N - 1, int(st // SCENE))) if st > 0 else 0
    into = st - k * SCENE if st > 0 else 0
    scr = Image.new("RGBA", (PW, PH))
    if k > 0 and into < SLIDE:
        p = inout(into / SLIDE)
        scr.paste(shots[k - 1], (int(-p * PW * .35), 0))
        dim = Image.new("RGBA", (PW, PH), (0, 0, 0, int(90 * p))); scr = Image.alpha_composite(scr, dim)
        scr.paste(shots[k], (int(PW * (1 - p)), 0))
    else:
        scr.paste(shots[k], (0, 0))
    return scr, k, into

def frame(t):
    img = bg.copy()
    # phone rises in during the intro, gently floats after
    rise = ease((t - 0.5) / 1.0)
    out = inout((t - (TOTAL - OUTRO)) / 0.7)
    oy = int((1 - rise) * 700 + out * 900 + 8 * math.sin(t * 1.6))
    if rise > 0 and out < 1:
        scr, k, into = screen_at(t)
        ph = phone.copy(); ph.paste(scr, (FX + BEZ, FY + BEZ), MASK)
        img.alpha_composite(ph.crop((0, -oy, W, H - oy)))
    img = Image.alpha_composite(img, fade)

    # headline: intro, then one per scene (fade + small rise)
    if t < INTRO:
        a = ease((t - 0.1) / 0.6) * (1 - inout((t - (INTRO - 0.3)) / 0.3))
        img = Image.alpha_composite(img, text_layer([(T["intro"][0], (255, 255, 255)), (T["intro"][1], ACCENT)], 300, a, int(30 * (1 - a))))
    elif t < TOTAL - OUTRO:
        st = t - INTRO; k = min(N - 1, int(st // SCENE)); into = st - k * SCENE
        a = ease(into / 0.4) * (1 - inout((into - (SCENE - 0.25)) / 0.25) if k < N - 1 else 1 - inout((t - (TOTAL - OUTRO)) / 0.3))
        _, l1, l2 = T["scenes"][k]
        img = Image.alpha_composite(img, text_layer([(l1, (255, 255, 255)), (l2, ACCENT)], 300, a, int(24 * (1 - a))))
    else:
        ot = t - (TOTAL - OUTRO)
        a = ease((ot - 0.4) / 0.6)
        s = int(220 * (0.85 + 0.15 * ease((ot - 0.4) / 0.6)))
        ic = rounded_icon(s); ic.putalpha(Image.eval(ic.getchannel("A"), lambda v: int(v * a)))
        img.alpha_composite(ic, ((W - s) // 2, 640 + (220 - s) // 2))
        img = Image.alpha_composite(img, text_layer([("BusMakro", (255, 255, 255))], 900, a, int(20 * (1 - a)), 92))
        b = ease((ot - 0.8) / 0.6)
        img = Image.alpha_composite(img, text_layer([(T["cta"], ACCENT)], 1030, b, int(20 * (1 - b)), 46))
        img = Image.alpha_composite(img, text_layer([(T["sub"], (200, 210, 228))], 1100, b, int(20 * (1 - b)), 34))
    return img.convert("RGB")

ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS),
                       "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", OUT],
                      stdin=subprocess.PIPE)
for n in range(int(TOTAL * FPS)):
    ff.stdin.write(frame(n / FPS).tobytes())
ff.stdin.close(); ff.wait()
print(OUT, f"{TOTAL:.1f}s")
