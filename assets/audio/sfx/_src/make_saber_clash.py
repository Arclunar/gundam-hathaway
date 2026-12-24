# Synthesises the beam-saber sounds (no samples): saber_clash_1..3.wav = two blades hit each other,
# saber_bind.wav = seamless loop of two blades pressed together. Run: python make_saber_clash.py
import os
import numpy as np
from scipy.io import wavfile

SR = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def band(x, lo, hi):
    """Circular band-pass with soft edges, so a loop stays a loop."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = 1 / (1 + (lo / np.maximum(f, 1e-3)) ** 4) / (1 + (f / hi) ** 4)
    return np.fft.irfft(np.fft.rfft(x) * g, len(x))


def unit(x):
    return x / np.max(np.abs(x))


def arcs(n, rng, rate, wrap):
    """Electric crackle: short ringing snaps at random moments. rate(t) = snaps per second."""
    out = np.zeros(n)
    m = int(0.02 * SR)
    t = np.arange(m) / SR
    at = 0.0
    while True:
        at += rng.exponential(1 / max(rate(at), 0.5))
        i = int(at * SR)
        if i >= n:
            return out
        f = rng.uniform(1400, 6500)
        snap = np.exp(-t * rng.uniform(250, 900)) * (np.sin(2 * np.pi * f * t) + 0.8 * rng.normal(size=m)) * rng.uniform(0.2, 1.0) ** 2
        idx = i + np.arange(m)
        if wrap:
            np.add.at(out, idx % n, snap)
        else:
            idx = idx[idx < n]
            out[idx] += snap[: len(idx)]


def clash(seed):
    rng = np.random.default_rng(seed)
    n = int(1.35 * SR)
    t = np.arange(n) / SR
    noise = rng.normal(size=n)
    crack = unit(band(noise, 900, 9000)) * np.exp(-t * 55)
    # plasma discharge: a harsh frequency-modulated tone that falls
    f = 190 + rng.uniform(1500, 2300) * np.exp(-t * rng.uniform(16, 22))
    ph = 2 * np.pi * np.cumsum(f) / SR
    zap = np.tanh(2.5 * np.sin(ph + 3.2 * np.exp(-t * 5) * np.sin(ph * 1.507))) * np.exp(-t * 8)
    # weight of two 30 m machines behind the blades
    fb = 46 + 75 * np.exp(-t * 22)
    thump = np.sin(2 * np.pi * np.cumsum(fb) / SR) * np.exp(-t * 7.5)
    # both beams ring against each other, slightly out of tune
    h = rng.uniform(104, 118)
    ring = sum(np.sin(2 * np.pi * h * k * d * t) / k for k in (1, 2, 3, 5, 7) for d in (1.0, 1.031)) * np.exp(-t * 4.2)
    sizzle = unit(band(rng.normal(size=n), 2500, 12000)) * np.exp(-t * 6) * (0.6 + 0.4 * np.sin(2 * np.pi * 57 * t))
    crackle = unit(arcs(n, rng, lambda s: 260 * np.exp(-s * 3.2), False)) * np.exp(-t * 1.6)
    x = 0.85 * crack + 0.80 * band(zap, 250, 9000) + 0.42 * thump + 0.40 * band(unit(ring), 180, 5000) + 0.50 * sizzle + 0.75 * crackle
    x = np.tanh(1.5 * x)
    x *= np.minimum(1, t / 0.0008) * np.minimum(1, (t[-1] - t) / 0.12)
    return x


def bind(seconds=4.0):
    rng = np.random.default_rng(77)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    whole = lambda f: round(f * seconds) / seconds  # whole cycles in the loop
    slow = lambda lo, hi: unit(band(rng.normal(size=n), lo, hi))
    a, b = whole(98), whole(103.25)
    beams = np.tanh(1.8 * (np.sin(2 * np.pi * a * t + 1.6 * np.sin(2 * np.pi * 2 * a * t)) + np.sin(2 * np.pi * b * t + 1.6 * np.sin(2 * np.pi * 3 * b * t))))
    grind = band(rng.normal(size=n), 500, 4200)
    grind = unit(grind) * (0.55 + 0.45 * np.sign(np.sin(2 * np.pi * a * t)) * 0.6) * (0.65 + 0.35 * slow(2, 9))
    sizzle = unit(band(rng.normal(size=n), 3500, 13000)) * (0.6 + 0.4 * slow(4, 18))
    crackle = unit(arcs(n, rng, lambda s: 85, True))
    x = 0.36 * band(beams, 90, 3500) * (0.85 + 0.15 * slow(1, 6)) + 0.75 * grind + 0.34 * sizzle + 0.85 * crackle
    return np.tanh(1.3 * x)


def save(name, x, peak_db):
    x = unit(x) * 10 ** (peak_db / 20)
    wavfile.write(os.path.join(OUT, name), SR, (x * 32767).astype(np.int16))
    w = x[: int(0.4 * SR)]
    print("%-18s %.2f s  peak %.1f dB  rms(first 0.4 s) %.1f dB" % (name, len(x) / SR, 20 * np.log10(np.max(np.abs(x))), 10 * np.log10(np.mean(w**2))))


for i, seed in enumerate((11, 23, 42)):
    save("saber_clash_%d.wav" % (i + 1), clash(seed), -5.0)
loop = bind()
save("saber_bind.wav", loop, -9.0)
step = abs(loop[0] - loop[-1])
assert step < 4 * np.percentile(np.abs(np.diff(loop)), 99), "loop seam clicks: %.3f" % step
