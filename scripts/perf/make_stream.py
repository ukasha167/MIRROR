"""Makes the recorded stream: a phone-size list that scrolls at 60 fps, as H.265 in scrcpy's wire format.

Usage: python3 -I make_stream.py <out> [width height]
File: 68-byte header (name[64], "h265"), size packet, then for each packet 12-byte header + Annex B payload.
"""
import random, struct, subprocess, sys, tempfile, os
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]
W, H = (int(sys.argv[2]), int(sys.argv[3])) if len(sys.argv) > 3 else (1080, 2340)
FPS, SECONDS = 60, 8
random.seed(9)
# The list repeats after LOOP pixels, so the last frame runs into the first.
ROW = 180
LOOP = ROW * 60
def f(size): return ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", size)
big, small = f(46), f(34)
words = "Network Display Sound Battery Storage Privacy Location Account System Apps Wallpaper Security About Backup Language Gestures".split()
page = Image.new("RGB", (W, LOOP + H), (250, 249, 252))
d = ImageDraw.Draw(page)
for r in range((LOOP + H) // ROW + 1):
    random.seed(r % 60); y = r * ROW
    c = tuple(random.randint(60, 220) for _ in range(3))
    d.ellipse((48, y + 40, 148, y + 140), fill=c)
    d.text((196, y + 36), " ".join(random.sample(words, 3)), font=big, fill=(25, 25, 30))
    d.text((196, y + 98), " ".join(random.sample(words, 5)).lower(), font=small, fill=(95, 95, 105))
    d.line((196, y + ROW - 1, W, y + ROW - 1), fill=(225, 225, 230), width=2)
n = FPS * SECONDS
hevc = tempfile.mktemp(suffix=".h265")
p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
    "-r", str(FPS), "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-c:v", "hevc_videotoolbox",
    "-b:v", "8M", "-g", str(n), "-bf", "0", "-realtime", "1", "-color_primaries", "bt709", "-color_trc", "bt709",
    "-colorspace", "bt709", "-color_range", "tv", "-f", "hevc", hevc], stdin=subprocess.PIPE)
import math
for i in range(n):
    # Flings: fast, then slow, always moving. Ends where it began.
    t = i / n
    y = LOOP * (t + 0.06 * math.sin(2 * math.pi * 4 * t) / (2 * math.pi) * 2)
    top = int(y) % LOOP
    p.stdin.write(page.crop((0, top, W, top + H)).tobytes())
p.stdin.close(); assert p.wait() == 0
data = open(hevc, "rb").read(); os.unlink(hevc)
# Split into NAL units, then into frames. A slice with first_slice_segment set starts a picture.
units, at = [], 0
import re
starts = [m.start() for m in re.finditer(b"\x00\x00\x01", data)]
for a, b in zip(starts, starts[1:] + [len(data)]):
    units.append(data[a + 3:b].rstrip(b"\x00") if b < len(data) else data[a + 3:])
CODE = b"\0\0\0\1"
params, frames, kinds = b"", [], []
for u in units:
    t = u[0] >> 1 & 63
    if t in (32, 33, 34):
        if not frames: params += CODE + u
    elif t < 32:
        if u[2] & 0x80: frames.append(b""); kinds.append(16 <= t <= 21)
        frames[-1] += CODE + u
print(len(frames), "frames,", sum(kinds), "key,", len(data) * 8 / SECONDS / 1e6, "Mbit/s")
with open(out, "wb") as o:
    o.write(b"recorded".ljust(64, b"\0") + b"h265")
    o.write(struct.pack(">III", 1 << 31, W, H))
    o.write(struct.pack(">II", 1 << 30, 0) + struct.pack(">I", len(params)) + params)
    for i, (x, k) in enumerate(zip(frames, kinds)):
        pts = i * 1_000_000 // FPS
        o.write(struct.pack(">QI", pts | (1 << 61 if k else 0), len(x)) + x)
