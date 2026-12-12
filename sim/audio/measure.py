"""Measure the aliasing that the 62.5 kHz -> 48 kHz conversion adds, for the current audio_i2s path and alternatives.

The core's mix changes at 62500 Hz (jt51 at 40 MHz / 10 / 64). audio_i2s loads the latest mix value at each
48 kHz LRCK; both rates are exact, so output n takes input floor(n * 125 / 96) (sample and hold).

Each method m has a linear, time-invariant part H_m(f) (sinc for hold, sinc^2 for linear interpolation, the FIR's
response for the polyphase filter) and a non-LTI part: images of the 62.5 kHz sequence folded by the 48 kHz
sampling. The error reported is Y_m - X * H_m within 20 Hz to 20 kHz, i.e. only the folded images, which no tone
control can undo. The LTI part (droop) is reported apart, against a plain hold (what the YM3012 DAC does).

Usage: python measure.py [wav ...]   (with no wav: tones only)
"""
import pathlib, sys, wave
import numpy as np

FS, R_UP, R_DN = 62500, 96, 125          # 62500 * 96 / 125 = 48000
FO = 48000
import os
BAND = (20.0, float(os.environ.get("BAND_HI", "20000")))


def sh(x):
    n = np.arange(len(x) * R_UP // R_DN)
    return x[(n * R_DN) // R_UP]


def lin(x):
    n = np.arange(len(x) * R_UP // R_DN)
    k, fr = np.divmod(n * R_DN, R_UP)
    fr = fr / R_UP
    return x[k] + fr * (x[(k + 1) % len(x)] - x[k])


def hermite(x):
    """4-point Catmull-Rom between x[k] and x[k+1]."""
    n = np.arange(len(x) * R_UP // R_DN)
    k, fr = np.divmod(n * R_DN, R_UP)
    t = fr / R_UP
    L = len(x)
    xm1, x0, x1, x2 = x[(k - 1) % L], x[k], x[(k + 1) % L], x[(k + 2) % L]
    c1 = 0.5 * (x1 - xm1)
    c2 = xm1 - 2.5 * x0 + 2 * x1 - 0.5 * x2
    c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1)
    return ((c3 * t + c2) * t + c1) * t + x0


def poly(x, taps=24, phases=64):
    """Kaiser-windowed sinc, `taps` per phase, cut at 20 kHz, phase index quantised to `phases` (Frazilpop-like)."""
    n = np.arange(len(x) * R_UP // R_DN)
    k, fr = np.divmod(n * R_DN, R_UP)
    ph = np.round(fr / R_UP * phases).astype(int)
    k = k + (ph == phases)
    ph = ph % phases
    fc = 21500.0 / FS
    j = np.arange(taps) - (taps // 2 - 1)            # taps around k: k-11 .. k+12
    t = j[None, :] - (np.arange(phases) / phases)[:, None]
    w = np.kaiser(taps, 8.0)[None, :]
    h = 2 * fc * np.sinc(2 * fc * t) * w
    h /= h.sum(1, keepdims=True)
    y = np.zeros(len(n))
    for i, jj in enumerate(j):
        y += h[ph, i] * x[(k + jj) % len(x)]
    return y


def rtl(x):
    """rtl/pocket/audio_resample.sv: its coefficients, rounding and saturation (test_resample.py proves them bit-exact).
    The poly* rows above weigh each tap with one window value for every phase, which keeps their images near -39 dB."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tools"))
    from gen_resample import table
    h = np.array(table(), dtype=float)
    n = np.arange(len(x) * R_UP // R_DN)
    k, ph = np.divmod(n * R_DN, R_UP)
    y = np.zeros(len(n))
    for i in range(h.shape[1]):
        y += h[ph, i] * x[(k + i - 15) % len(x)]
    return np.clip(np.floor((y + 65536) / 131072), -32768, 32767)


def H(method, f):
    s = np.sinc(f / FS)
    d = np.exp(-1j * np.pi * f / FS)
    if method == "hold":
        return s * d
    if method == "linear":
        return s * s
    return None                     # hermite, poly: estimated from the data


AWEIGHT = False


def AW(f):
    """IEC 61672 A-weighting, power."""
    f2 = f * f
    ra = (12194.0**2 * f2 * f2) / ((f2 + 20.6**2) * np.sqrt((f2 + 107.7**2) * (f2 + 737.9**2)) * (f2 + 12194.0**2))
    return (ra / 0.7943) ** 2       # 0 dB at 1 kHz


METHODS = {"hold": sh, "linear": lin, "poly24x64": poly,
           "poly16x96": lambda x: poly(x, 16, 96), "poly24x96": lambda x: poly(x, 24, 96), "poly32x96": lambda x: poly(x, 32, 96), "rtl": rtl}


def analyse(x, name):
    N = (len(x) // (R_DN * 64)) * (R_DN * 64)
    x = x[:N] - x[:N].mean()
    M = N * R_UP // R_DN
    X = np.fft.rfft(x)
    fx = np.fft.rfftfreq(N, 1 / FS)
    fo = np.fft.rfftfreq(M, 1 / FO)
    band = (fo >= BAND[0]) & (fo <= BAND[1])
    Xb = X[: len(fo)] * (M / N)                       # same bins, 48 kHz scaling
    out = {}
    for m, fn in METHODS.items():
        Y = np.fft.rfft(fn(x))
        h = H(m, fo)
        if h is None:                                  # LTI part per 1/3-octave-ish band: LS fit of Y on X
            h = np.ones(len(fo), complex)
            edges = np.arange(BAND[0], BAND[1] + 10, 10.0)   # 10 Hz bands: H barely moves inside one
            for a, b in zip(edges[:-1], edges[1:]):
                s = (fo >= a) & (fo < b)
                den = np.sum(np.abs(Xb[s]) ** 2)
                if den > 0:
                    h[s] = np.sum(Y[s] * np.conj(Xb[s])) / den
        E = Y - Xb * h
        wgt = AW(fo[band]) if AWEIGHT else 1.0
        ps = np.sum(wgt * np.abs(Xb[band] * h[band]) ** 2)
        pe = np.sum(wgt * np.abs(E[band]) ** 2)
        out[m] = 10 * np.log10(ps / pe) if pe > 0 else np.inf
    print(f"{name:>18}: " + "  ".join(f"{m} {v:6.1f} dB" for m, v in out.items()))
    return out


def tones():
    for f in (440, 1000, 2000, 5000, 8000, 12000, 16000):
        k = np.arange(R_DN * 64 * 40)
        # bin-exact tone so the analysis has no leakage
        cyc = round(f * len(k) / FS)
        x = 30000 * np.sin(2 * np.pi * cyc * k / len(k))     # 16-bit levels: rtl rounds to integers
        analyse(x, f"tone {f} Hz")


def droop():
    for f in (5000, 10000, 15000, 20000):
        print(f"droop at {f:5d} Hz vs plain hold: linear {20*np.log10(np.sinc(f/FS)):+.2f} dB")


if __name__ == "__main__":
    if "--aweight" in sys.argv:
        AWEIGHT = True; sys.argv.remove("--aweight")
    print("A-weighted" if AWEIGHT else "unweighted")
    print("SNR = in-band signal / in-band folded images, 20 Hz - 20 kHz")
    tones()
    for p in sys.argv[1:]:
        w = wave.open(p)
        a = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels())[:, 0].astype(float)
        nz = np.flatnonzero(np.abs(a) > 0)
        analyse(a[nz[0]:nz[-1]], p)
    droop()
