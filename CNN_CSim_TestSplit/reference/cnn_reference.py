"""Software reference for the CNN C simulation.

Runs the deployed CNN weights (../hls_source/weights_cstyle) on the same
1,833 test windows (../test_split.bin) twice:
  * in floating point (= the PyTorch model), and
  * in an exact copy of the HLS number format ap_fixed<32,16>
    (truncation of every product, 32-bit wrap-around),
and compares both with the Vitis C simulation (../results/csim_predictions.csv).
Needs only numpy.   python cnn_reference.py
"""
import re, struct, csv, pathlib
import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
W = HERE.parent / 'hls_source' / 'weights_cstyle'
def ld(n): return np.array([float(v) for v in re.findall(r'-?\d+\.?\d*(?:[eE][-+]?\d+)?', (W / n).read_text())])
L1 = ld('CNN_L1W.txt').reshape(12, 6, 7); DW1 = ld('CNN_DW1W.txt').reshape(12, 5)
PW1 = ld('CNN_L2W.txt').reshape(20, 12); B1 = ld('CNN_L2B.txt')
DW2 = ld('CNN_DW2W.txt').reshape(20, 5); PW2 = ld('CNN_L3W.txt').reshape(26, 20); B2 = ld('CNN_L3B.txt')
FW = ld('FC_L1W.txt').reshape(5, 1976); FB = ld('FC_L1B.txt')

raw = (HERE.parent / 'test_split.bin').read_bytes()
n = struct.unpack('<i', raw[:4])[0]
X = np.frombuffer(raw, '<i2', n * 1860, 4).reshape(n, 310, 6).transpose(0, 2, 1).astype(np.int64)
y = np.frombuffer(raw, np.uint8, n, 4 + 2 * n * 1860).astype(int)
CLASSES = ['circle', 'idle', 'line', 'square', 'triangle']

def patches(x, k, stride, pad, dil):
    T = x.shape[2]; xp = np.pad(x, ((0, 0), (0, 0), (pad, pad)))
    To = (T + 2 * pad - dil * (k - 1) - 1) // stride + 1
    return xp[:, :, np.arange(To)[:, None] * stride + np.arange(k)[None, :] * dil]   # N,C,To,k

def float_forward(x):
    r = lambda a: np.maximum(a, 0)
    h = r(np.einsum('nctk,ock->not', patches(x, 7, 1, 3, 1), L1))
    h = r(np.einsum('nctk,ck->nct', patches(h, 5, 2, 2, 1), DW1))
    h = r(np.einsum('nct,oc->not', h, PW1) + B1[None, :, None])
    h = r(np.einsum('nctk,ck->nct', patches(h, 5, 2, 2, 2), DW2))
    h = r(np.einsum('nct,oc->not', h, PW2) + B2[None, :, None])
    return (h.reshape(len(h), -1) @ FW.T + FB).argmax(1)

F = 16
q = lambda w: np.floor(w * 2 ** F).astype(np.int64)                 # float -> ap_fixed<32,16> (AP_TRN)
wrap = lambda a: ((a + 2 ** 31) % 2 ** 32) - 2 ** 31                 # AP_WRAP
L1q, DW1q, PW1q, B1q, DW2q, PW2q, B2q, FWq, FBq = [q(a) for a in (L1, DW1, PW1, B1, DW2, PW2, B2, FW, FB)]

def fixed_forward(x):
    r = lambda a: np.where(a < 0, 0, a)
    h = r(wrap(np.einsum('nctk,ock->not', patches(x, 7, 1, 3, 1), L1q)))          # integer input: exact
    h = r(wrap(((patches(h, 5, 2, 2, 1) * DW1q[None, :, None, :]) >> F).sum(-1)))
    h = r(wrap(((h[:, None] * PW1q[None, :, :, None]) >> F).sum(2) + B1q[None, :, None]))
    h = r(wrap(((patches(h, 5, 2, 2, 2) * DW2q[None, :, None, :]) >> F).sum(-1)))
    h = r(wrap(((h[:, None] * PW2q[None, :, :, None]) >> F).sum(2) + B2q[None, :, None]))
    s = wrap(((h.reshape(len(h), -1)[:, None, :] * FWq[None]) >> F).sum(-1) + FBq[None])
    pred = np.full(len(s), -1); best = np.full(len(s), -126 * 2 ** F)       # same argmax as the IP
    for j in range(5):
        m = s[:, j] > best; pred[m] = j; best[m] = s[m, j]
    return pred

pf = np.concatenate([float_forward(X[i:i + 100].astype(float)) for i in range(0, n, 100)])
px = np.concatenate([fixed_forward(X[i:i + 40]) for i in range(0, n, 40)])
print(f'float model           : {100 * (pf == y).mean():.2f} %  ({(pf == y).sum()}/{n})')
print(f'ap_fixed<32,16> model : {100 * (px == y).mean():.2f} %  ({(px == y).sum()}/{n})')
print(f'float vs fixed agree  : {(pf == px).sum()}/{n}')
c = HERE.parent / 'results' / 'csim_predictions.csv'
if c.exists():
    ps = np.array([int(r['prediction']) for r in csv.DictReader(c.open())])
    print(f'C-sim accuracy        : {100 * (ps == y).mean():.2f} %')
    print(f'C-sim vs float agree  : {(ps == pf).sum()}/{n}   C-sim vs fixed model: {(ps == px).sum()}/{n}')
