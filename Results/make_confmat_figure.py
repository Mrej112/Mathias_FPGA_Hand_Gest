"""Live board tests: the three confusion matrices with recall (rows) and
precision (columns). Run from this folder:  python make_confmat_figure.py

(a) and (b) are counted from the logged live tests in ../Dataset/live_tests
(X = class number printed by the board, y = the gesture that was drawn).
(c) counts are taken from the team's live-test matrix
(../Dataset/live_tests/SNN_XC7S6_confusion_matrix.pdf)."""
import glob, os
import numpy as np, matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams.update({'font.family': 'serif', 'font.size': 8})
CLS = ['circle', 'square', 'triangle', 'line', 'idle']; AB = ['circ.', 'sq.', 'tri.', 'line', 'idle']
LOGS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Dataset', 'live_tests')
# class number -> name, as each network numbers its outputs
CNN_OUT = ['circle', 'idle', 'line', 'square', 'triangle']   # CNN: alphabetical
SNN_OUT = ['circle', 'square', 'triangle', 'line', 'idle']   # SNN: CLASS_FOLDERS order


def count(folder, out_names):
    m = np.zeros((5, 5), int)
    for f in sorted(glob.glob(os.path.join(LOGS, folder, '*.npz'))):
        d = np.load(f)
        for true, pred in zip(d['y'], d['X']):
            m[CLS.index(str(true).lower()), CLS.index(out_names[int(pred)])] += 1
    return m


M = {'(a) CNN, PYNQ-Z2': count('CNN_PYNQ', CNN_OUT),
     '(b) SNN, PYNQ-Z2': count('SNN_PYNQ', SNN_OUT),
     '(c) SNN, XC7S6 (SPI)': np.array([[30, 10, 10, 0, 0], [3, 26, 16, 5, 0], [3, 3, 29, 15, 0], [0, 1, 6, 37, 6], [0, 0, 0, 2, 48]]),
     '(d) SNN, own XC7S6, I2C build': count('SNN_XC7S6_I2C', SNN_OUT)}
for t, m in M.items():
    print(f'{t}, {m.sum()} gestures: accuracy {100 * np.trace(m) / m.sum():.1f} %')


def draw(mats, fname, width):
    ratios = [8.0 / 6.3] + [1] * (len(mats) - 1)   # first panel also holds the row labels
    fig, axs = plt.subplots(1, len(mats), figsize=(width, 2.35), gridspec_kw={'width_ratios': ratios})
    for k, (ax, (title, m)) in enumerate(zip(axs, mats.items())):
        m = np.array(m); rec = np.diag(m) / m.sum(1); pre = np.diag(m) / m.sum(0); frac = m / m.sum(1, keepdims=True)
        ax.imshow(frac, cmap='Blues', vmin=0, vmax=1.15, extent=(-0.5, 4.5, 4.5, -0.5))
        for i in range(5):
            for j in range(5):
                ax.text(j, i, str(m[i, j]), ha='center', va='center', fontsize=7.5, color='white' if frac[i, j] > 0.55 else 'black')
            ax.text(5.2, i, f'{100 * rec[i]:.0f}', ha='center', va='center', fontsize=7, color='0.3')
            ax.text(i, -0.95, AB[i], ha='center', va='center', fontsize=7)
            ax.text(i, 5.0, f'{100 * pre[i]:.0f}', ha='center', va='center', fontsize=7, color='0.3')
            if k == 0: ax.text(-0.65, i, CLS[i], ha='right', va='center', fontsize=7)
        ax.text(5.2, -0.95, 'R %', ha='center', va='center', fontsize=7, color='0.3')
        if k == 0: ax.text(-0.65, 5.0, 'P %', ha='right', va='center', fontsize=7, color='0.3')
        ax.text(2, -1.75, 'predicted', ha='center', va='center', fontsize=7, color='0.3')
        ax.set_xlim(-0.6 if k else -2.3, 5.7); ax.set_ylim(5.4, -2.1); ax.axis('off')
        ax.set_title(f'{title}\n{m.sum()} gestures, {100 * np.trace(m) / m.sum():.1f} %', fontsize=8, pad=2)
    fig.tight_layout(pad=0.2, w_pad=0.4); fig.savefig(fname + '.pdf', bbox_inches='tight', pad_inches=0.03); fig.savefig(fname + '.png', dpi=220, bbox_inches='tight', pad_inches=0.03)


keys = list(M)
draw({k: M[k] for k in keys[:3]}, 'confmat_live_3', 6.5)
draw(M, 'confmat_live_4', 7.2)
