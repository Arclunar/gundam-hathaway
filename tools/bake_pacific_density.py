"""Bake periodic cloud density + outward gradients. Run from project root with the Godot executable as argument."""
from pathlib import Path
import subprocess, sys, tempfile
import numpy as np
from scipy.ndimage import gaussian_filter, zoom

N = 128
rng = np.random.default_rng(20260918)
density = np.zeros((N,)*3, np.float32)
for cells, weight in [(4, .55), (8, .32), (16, .21), (32, .13), (64, .075)]:
    grid = rng.standard_normal((cells,)*3, dtype=np.float32)
    octave = zoom(grid, N/cells, mode='grid-wrap', grid_mode=True, order=3)
    # Fold the noise to form rounded lobes separated by narrow hollows.
    density += weight * (octave - .45 * np.abs(octave))
density = (density-density.mean())/density.std()
smooth = gaussian_filter(density, 1.35, mode='wrap')
rgba = np.empty((*density.shape,4),np.uint8)
for channel, axis in enumerate((2,1,0)):
    diff = np.roll(smooth,1,axis)-np.roll(smooth,-1,axis)
    rgba[...,channel] = np.clip(128+diff*260,0,255)
rgba[...,3] = np.clip(128+density*49,0,255)
target = Path('assets/textures/pacific_density.res').resolve()
with tempfile.TemporaryDirectory() as folder:
    tmp = Path(folder)
    rgba.tofile(tmp/'density.bin')
    script = tmp/'bake_pacific_density.gd'
    script.write_text("""extends SceneTree
func _initialize():
    var n := 128
    var raw := FileAccess.get_file_as_bytes("res://density.bin")
    var slices: Array[Image] = []
    var stride := n*n*4
    for z in n:
        slices.append(Image.create_from_data(n,n,false,Image.FORMAT_RGBA8,raw.slice(z*stride,(z+1)*stride)))
    var volume := ImageTexture3D.new()
    if volume.create(Image.FORMAT_RGBA8,n,n,n,false,slices) != OK:
        quit(1)
        return
    quit(ResourceSaver.save(volume,"res://pacific_density.res",ResourceSaver.FLAG_COMPRESS))
""",encoding='utf8')
    subprocess.run([sys.argv[1],'--minimized','--resolution','64x64','--audio-driver','Dummy','--path',folder,'--script',str(script)], check=True,timeout=35)
    packed = (tmp/target.name).read_bytes()
    if len(packed) < N**3:
        raise RuntimeError("Missing baked volume data")
    target.write_bytes(packed)

