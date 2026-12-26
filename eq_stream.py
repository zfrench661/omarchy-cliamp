#!/usr/bin/env python3
"""
Lightweight 22-band PipeWire/Pulse live EQ spectrum streamer for io.github.zfrench661.cliamp.
Captures @DEFAULT_MONITOR@ via parec (auto-follows sink switches), computes
log-spaced FFT bars with Monstercat-style smoothing and auto-gain, and prints
semicolon-delimited 0..100 integer levels to stdout.
"""

import math
import subprocess
import sys
import numpy as np

RATE = 44100
CHUNK = 1024  # ~43 fps
N_BARS = 22
F_MIN = 55.0
F_MAX = 11000.0


def build_band_bins():
    freqs = np.fft.rfftfreq(CHUNK, d=1.0 / RATE)
    edges = np.geomspace(F_MIN, F_MAX, N_BARS + 1)
    bands = []
    for i in range(N_BARS):
        idx = np.where((freqs >= edges[i]) & (freqs < edges[i + 1]))[0]
        if len(idx) == 0:
            nearest = int(np.argmin(np.abs(freqs - edges[i])))
            idx = np.array([nearest])
        bands.append(idx)
    return bands


def main():
    bands = build_band_bins()
    window = np.hanning(CHUNK).astype(np.float32)
    # Gentle pink-noise tilt so highs aren't buried relative to bass
    tilt = np.linspace(0.75, 2.2, N_BARS, dtype=np.float32)

    cmd = [
        "parec",
        "--device=@DEFAULT_MONITOR@",
        "--format=s16le",
        f"--rate={RATE}",
        "--channels=1",
        "--latency-msec=25",
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    smooth = np.zeros(N_BARS, dtype=np.float32)
    peak_env = 0.08
    byte_chunk = CHUNK * 2

    try:
        while True:
            raw = proc.stdout.read(byte_chunk)
            if not raw or len(raw) < byte_chunk:
                break
            samples = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
            rms = float(np.sqrt(np.mean(samples * samples)))

            if rms < 0.0004:
                smooth *= 0.72
                vals = np.clip(smooth * 100.0, 0, 100).astype(int)
                sys.stdout.write(";".join(str(int(v)) for v in vals) + "\n")
                sys.stdout.flush()
                continue

            spec = np.abs(np.fft.rfft(samples * window)) / (CHUNK * 0.5)
            raw_bars = np.array([float(np.mean(spec[idx])) for idx in bands], dtype=np.float32) * tilt

            # Log compression + adaptive auto-gain
            comp = np.log1p(raw_bars * 48.0) / math.log1p(48.0)
            frame_max = float(np.max(comp))
            if frame_max > peak_env:
                peak_env = peak_env * 0.65 + frame_max * 0.35
            else:
                peak_env = max(0.06, peak_env * 0.992)

            norm = np.clip(comp / max(peak_env, 0.06), 0.0, 1.0)

            # Monstercat neighbor smoothing
            blended = norm.copy()
            for i in range(N_BARS):
                l = norm[i - 1] if i > 0 else norm[i]
                r = norm[i + 1] if i < N_BARS - 1 else norm[i]
                blended[i] = 0.65 * norm[i] + 0.175 * l + 0.175 * r

            # Fast attack, smooth gravity decay
            for i in range(N_BARS):
                if blended[i] >= smooth[i]:
                    smooth[i] = smooth[i] * 0.35 + blended[i] * 0.65
                else:
                    smooth[i] = smooth[i] * 0.76 + blended[i] * 0.24

            vals = np.clip(smooth * 100.0, 0, 100).astype(int)
            sys.stdout.write(";".join(str(int(v)) for v in vals) + "\n")
            sys.stdout.flush()
    finally:
        if proc.stdout:
            try:
                proc.stdout.close()
            except OSError:
                pass
        proc.terminate()
        try:
            proc.wait(timeout=1)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


if __name__ == "__main__":
    main()
