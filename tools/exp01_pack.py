"""python tools/exp01_pack.py path/to/Explosion02HD-flipbooks.zip (numpy, Pillow)."""
import hashlib
import sys
from pathlib import Path
from zipfile import ZipFile
import numpy as np
from PIL import Image

source = Path(sys.argv[1])
if hashlib.sha256(source.read_bytes()).hexdigest() != "e50413b9b7adaf2b85ee81c25fcf8e6ee9365e9912f2fa6b35875e25d5ddf3e6":
    raise ValueError("Expected the Unity Labs Explosion02HD CC0 archive")
with ZipFile(source) as archive:
    data = archive.read("Explosion02HD_5x5.exr")
# This specific uncompressed EXR has a nonstandard header. Each scanline
# consists of y, byte count, then planar A B G R half floats.
stride = 8 + 2048 * 8
rows = np.frombuffer(data[-2048*stride:], "<u4").reshape(2048, -1)
assert sorted(rows[:, 0]) == list(range(2048)) and np.all(rows[:, 1] == stride-8)
pixels = rows[rows[:, 0].argsort(), 2:].copy().view("<f2").reshape(2048,4,2048)
alpha, blue, green, red = pixels.astype(np.float32).transpose(1,0,2)
# Store log radiance, cool smoke relief and hot core detail as linear data.
packed = np.stack([np.log2(1+red*8)/10.3, green*24, np.log2(1+blue)/7.4, alpha], axis=-1)
dest = Path(__file__).resolve().parents[1]/"assets/vfx/exp01/thermal.png"
Image.fromarray(np.rint(packed.clip(0,1)*255).astype(np.uint8)).save(dest)

