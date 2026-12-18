"""Size and compress the retouched PNGs into images/*.webp (<=150 KB each).
usage: python3 tools/pack.py <retouch-out-dir>   (needs Pillow)"""
import io, os, sys
from PIL import Image
SIZES = {'us-kiss': (880, 1100), 'us-plane': (800, 1000), 'us-run': (640, 800), 'us-cheryl': (800, 800)}
out = os.path.join(os.path.dirname(__file__), '..', 'images')
for name, size in SIZES.items():
    im = Image.open(os.path.join(sys.argv[1], name + '.png')).convert('RGB').resize(size, Image.LANCZOS)
    for q in (86, 84, 82, 80, 78, 76, 74, 72):
        b = io.BytesIO(); im.save(b, 'WEBP', quality=q, method=6)
        if b.tell() <= 150_000: break
    open(os.path.join(out, name + '.webp'), 'wb').write(b.getvalue())
    print(name, size, 'q', q, b.tell() // 1024, 'KB')
