"""Filter analysis figures from the deployed fixed-point coefficients.

  filter_delay_polezero.pdf/png : group delay of FIR and IIR (with the measured
                                  delays) and the IIR poles/zeros (stability check)
  iir_2hz_6hz_demo.png          : 2 Hz followed by 6 Hz through the IIR
Also prints the -3 dB points, the IIR pole radii and where the FIR zeros sit.
Needs numpy, scipy, matplotlib.   python make_filter_figures.py
"""
import re, pathlib
import numpy as np, matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from scipy import signal

M = pathlib.Path(__file__).resolve().parent.parent / 'Filter_Cost_XC7S6' / 'model'
fs = 104
txt = (M / 'FIR104Hz_lowpassPb6Sb12.coe').read_text()
h = np.array([int(v, 16) for v in re.findall(r'[0-9A-Fa-f]+', txt.split('CoefData')[1].split('=')[1])], float)
h[h > 32767] -= 65536
h /= 2 ** 17                                                         # s16,17
S = np.loadtxt(M / 'iir_sos_coeffs.txt', delimiter=',')
sos = np.array([[r[0] / 2 ** 15, r[1] / 2 ** 15, r[2] / 2 ** 15, 1, r[3] / 2 ** 14, r[4] / 2 ** 14] for r in S])
b, a = signal.sos2tf(sos); z, p, k = signal.sos2zpk(sos)

w, H = signal.sosfreqz(sos, worN=8192, fs=fs); wf, HF = signal.freqz(h, worN=8192, fs=fs)
print('-3 dB: FIR %.2f Hz, IIR %.2f Hz' % (wf[np.argmax(20 * np.log10(abs(HF)) < -3)], w[np.argmax(20 * np.log10(abs(H)) < -3)]))
for pp in p[p.imag > 0]:
    print('IIR pole |p| = %.3f at %.1f Hz (stable: %s)' % (abs(pp), np.angle(pp) * fs / 2 / np.pi, abs(pp) < 1))
zf = np.roots(h); on = np.isclose(abs(zf), 1, atol=1e-3)
print('FIR: %d zeros, %d on the unit circle (%.1f-%.1f Hz), poles all at z = 0' % (len(zf), on.sum(), min(abs(np.angle(zf[on]))) * fs / 2 / np.pi, max(abs(np.angle(zf[on]))) * fs / 2 / np.pi))

plt.rcParams.update({'font.family': 'serif', 'font.size': 9})
f = np.linspace(0.02, 15, 1500)
_, gd = signal.group_delay((b, a), w=f, fs=fs); gd = gd / fs * 1000
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(6.3, 2.55), gridspec_kw={'width_ratios': [1.75, 1]})
ax1.axvspan(0.5, 5, color='0.92', lw=0); ax1.text(2.75, 214, 'gesture band', ha='center', fontsize=8, color='0.35')
ax1.fill_between([0.5, 5], 146, 157, color='C0', alpha=0.25, lw=0); ax1.fill_between([0.5, 5], 70, 83, color='C1', alpha=0.3, lw=0)
ax1.plot([0, 15], [(len(h) - 1) / 2 / fs * 1000] * 2, color='C0', lw=1.4, label='FIR (constant)')
ax1.plot(f, gd, color='C1', lw=1.4, ls='--', label='IIR')
ax1.text(0.7, 160, 'measured', fontsize=7.5, color='C0'); ax1.text(0.7, 57, 'measured', fontsize=7.5, color='C1')
ax1.set(xlim=(0, 12), ylim=(0, 230), xlabel='Frequency (Hz)', ylabel='Delay (ms)'); ax1.set_title('(a) Group delay', fontsize=9)
ax1.legend(loc='upper right', fontsize=7.5, frameon=False)
t = np.linspace(0, 2 * np.pi, 400); ax2.plot(np.cos(t), np.sin(t), color='0.5', lw=0.8)
ax2.axhline(0, color='0.85', lw=0.6); ax2.axvline(0, color='0.85', lw=0.6)
th = 2 * np.pi * np.linspace(0.5, 5, 50) / fs; ax2.plot(np.cos(th), np.sin(th), color='0.25', lw=3)
ax2.plot(z.real, z.imag, 'o', mfc='none', mec='k', ms=5, label='zeros'); ax2.plot(p.real, p.imag, 'x', color='C1', ms=6, mew=1.5, label='poles')
for pp, y0 in zip(sorted(p[p.imag > 0], key=lambda q: -abs(q)), (0.62, 0.30)):
    ax2.annotate(f'|p| = {abs(pp):.2f}, {np.angle(pp) * fs / 2 / np.pi:.1f} Hz', xy=(pp.real, pp.imag), xytext=(-0.55, y0), fontsize=7,
                 arrowprops=dict(arrowstyle='-', color='0.5', lw=0.6))
ax2.set_aspect('equal'); ax2.set(xlim=(-1.15, 1.2), ylim=(-1.15, 1.15), xticks=[-1, 0, 1], yticks=[-1, 0, 1], xlabel='Re', ylabel='Im')
ax2.set_title('(b) IIR poles and zeros', fontsize=9); ax2.legend(loc='lower left', fontsize=7, frameon=False)
for ax in (ax1, ax2):
    for s in ('top', 'right'): ax.spines[s].set_visible(False)
fig.tight_layout(pad=0.4); fig.savefig('filter_delay_polezero.pdf'); fig.savefig('filter_delay_polezero.png', dpi=200)

tt = np.arange(int(3.2 * fs)) / fs; x = np.zeros_like(tt)
m1 = (tt >= 0.2) & (tt < 1.2); x[m1] = np.sin(2 * np.pi * 2 * (tt[m1] - 0.2))
m2 = (tt >= 1.2) & (tt < 1.7); x[m2] = np.sin(2 * np.pi * 6 * (tt[m2] - 1.2))
y = signal.sosfilt(sos, x) / abs(signal.sosfreqz(sos, worN=[0], fs=fs)[1][0])
fig, ax = plt.subplots(figsize=(6.3, 2.3))
ax.plot(tt, x, color='0.6', lw=1.1, label='input: 2 Hz, then 6 Hz'); ax.plot(tt, y, color='C1', lw=1.4, label='IIR output')
ax.axvline(1.2, color='0.75', ls=':', lw=0.8)
ax.set(xlim=(0, 2.6), ylim=(-1.5, 1.45), xlabel='Time (s)', ylabel='Signal'); ax.legend(loc='lower left', fontsize=7.5, frameon=False)
for s in ('top', 'right'): ax.spines[s].set_visible(False)
fig.tight_layout(pad=0.4); fig.savefig('iir_2hz_6hz_demo.png', dpi=200)
print('figures written')
