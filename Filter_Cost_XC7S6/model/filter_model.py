#!/usr/bin/env python3
"""
Bit-exact model of the FIR and IIR filters in imu_filter_stream.vhd.

  * reads the MATLAB exports (FIR .coe file, IIR iir_sos_coeffs.txt)
  * computes exactly what the hardware computes (same rounding, shifts, saturation)
  * writes the test vectors used by sim/tb_imu_filter_stream.v
  * prints the measured response of the fixed-point filters

Normally called by tools/update_filters.py.
Usage:  python filter_model.py <fir.coe> <iir_sos_coeffs.txt> <out_dir>
"""
import sys, os, math, random

FIR_FRAC   = 17      # s16,17 (as exported by Filter Designer) - change if your FIR has another format
IIR_BFRAC  = 15      # numerator   s16,15
IIR_AFRAC  = 14      # denominator s16,14
IIR_GUARD  = 8       # extra fractional bits inside the IIR
NCH        = 6       # gx gy gz ax ay az

def s16(v):  return v - 65536 if v >= 32768 else v
def sat(v, bits):
    hi = (1 << (bits - 1)) - 1; lo = -(1 << (bits - 1))
    return hi if v > hi else lo if v < lo else v

def read_coe(path):
    txt = open(path).read()
    radix = 16
    for line in txt.splitlines():
        if line.strip().lower().startswith('radix'):
            radix = int(line.split('=')[1].strip(' ;'))
    data = txt[txt.lower().index('coefdata') :].split('=', 1)[1]
    vals = [v.strip() for v in data.replace(';', ',').replace('\n', ',').split(',') if v.strip()]
    vals = [int(v, radix) for v in vals]
    return [s16(v) if radix == 16 else v for v in vals]

def read_sos(path):
    rows = []
    for line in open(path):
        line = line.strip()
        if line:
            rows.append([int(float(v)) for v in line.replace(';', ',').split(',') if v.strip()])
    return rows                     # each row: b0 b1 b2 a1 a2

class FIR:
    def __init__(self, h): self.h = h; self.dl = [0] * len(h)
    def step(self, x):
        self.dl = [x] + self.dl[:-1]
        acc = sum(c * d for c, d in zip(self.h, self.dl))
        return sat((acc + (1 << (FIR_FRAC - 1))) >> FIR_FRAC, 16)

class IIR:
    def __init__(self, sos):
        self.sos = sos
        self.st = [[0, 0, 0, 0] for _ in sos]       # x1 x2 y1 y2 per section
        self.peak = 0
    def step(self, x):
        v = x << IIR_GUARD
        for s, (b0, b1, b2, a1, a2) in enumerate(self.sos):
            x1, x2, y1, y2 = self.st[s]
            acc = b0 * v + b1 * x1 + b2 * x2 - ((a1 * y1 + a2 * y2) << (IIR_BFRAC - IIR_AFRAC))
            y = sat((acc + (1 << (IIR_BFRAC - 1))) >> IIR_BFRAC, 32)
            self.st[s] = [v, x1, y, y1]
            self.peak = max(self.peak, abs(y))
            v = y
        return sat((v + (1 << (IIR_GUARD - 1))) >> IIR_GUARD, 16)

def gain_db(make, f, fs=104.0, amp=8000, n=3000):
    flt = make(); out = []
    for i in range(n):
        out.append(flt.step(int(round(amp * math.sin(2 * math.pi * f * i / fs)))))
    tail = out[n // 2:]
    a = max(abs(v) for v in tail)
    return 20 * math.log10(max(a, 0.5) / amp)

def main():
    run(sys.argv[1], sys.argv[2], sys.argv[3])

def run(coe, sos_path, out):
    h = read_coe(coe); sos = read_sos(sos_path)
    print('FIR taps', len(h), 'sum', sum(h), 'DC gain', sum(h) / 2**FIR_FRAC)
    print('IIR sections', sos)

    # ---------- response of the fixed-point filters ----------
    for f in (0.5, 2, 5, 6, 8, 10, 12, 15, 25, 40):
        print(f'{f:5.1f} Hz   FIR {gain_db(lambda: FIR(h), f):7.2f} dB   IIR {gain_db(lambda: IIR(sos), f):7.2f} dB')

    # ---------- headroom / limit cycles ----------
    flt = IIR(sos)
    for i in range(4000):                       # worst case: full-scale square near the passband edge
        flt.step(32767 if (i // 8) % 2 == 0 else -32768)
    print('IIR peak internal |y| =', flt.peak, ' (32-bit limit', 2**31 - 1, ')')
    zero_out = [flt.step(0) for _ in range(3000)]
    print('IIR output after input goes to 0 (last 10):', zero_out[-10:])

    # ---------- test vectors for sim/tb_imu_filter_stream.v ----------
    random.seed(1)
    N = 400
    fs = 104.0
    def stim(ch, n):
        if ch == 0: return 0 if n < 20 else 8192                                  # step (1 g)
        if ch == 1: return int(round(6000 * math.sin(2 * math.pi * 2 * n / fs)))   # 2 Hz
        if ch == 2: return int(round(6000 * math.sin(2 * math.pi * 15 * n / fs)))  # 15 Hz
        if ch == 3: return int(round(9000 * math.sin(2 * math.pi * (0.5 + 0.06 * n) * n / fs)))  # chirp
        if ch == 4: return random.randint(-32768, 32767)                          # full-scale noise
        return 32767 if (n // 6) % 2 == 0 else -32768                             # full-scale square
    xin = [[stim(c, n) for c in range(NCH)] for n in range(N)]
    firs = [FIR(h) for _ in range(NCH)]; iirs = [IIR(sos) for _ in range(NCH)]
    yf = [[firs[c].step(xin[n][c]) for c in range(NCH)] for n in range(N)]
    yi = [[iirs[c].step(xin[n][c]) for c in range(NCH)] for n in range(N)]
    def hexrow(r): return ''.join(f'{v & 0xFFFF:04x}' for r_ in [r] for v in reversed(r_))   # ch0 in low bits
    os.makedirs(out, exist_ok=True)
    for name, rows in (('tv_in.mem', xin), ('tv_fir.mem', yf), ('tv_iir.mem', yi)):
        with open(os.path.join(out, name), 'w') as fh:
            fh.write('\n'.join(hexrow(r) for r in rows) + '\n')
    print('wrote', N, 'vectors to', out)
    print('FIR saturations in vectors:', sum(v in (32767, -32768) for r in yf for v in r),
          ' IIR:', sum(v in (32767, -32768) for r in yi for v in r))

if __name__ == '__main__':
    main()
