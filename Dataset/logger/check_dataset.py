#!/usr/bin/env python3
"""
check_dataset.py - check the gestures in dataset.npz (written by logger.py)
and optionally keep only the best N of each shape.

For every window (310 samples of ax ay az gx gy gz, raw counts) it
  1. rebuilds the drawn path = POSITION of the board:
       gyro -> orientation, accelerometer rotated into a fixed frame, gravity
       removed, integrated twice, velocity forced to 0 before and after the
       movement (removes most drift; sizes in cm are approximate),
  2. measures the shape:
       corners    sharp turns in the path (square 3-4, triangle 2-3, circle 0-2;
                  one fewer when the drawing starts at a corner)
       sweep      degrees of a circle drawn (360 = full circle)
       roundness  1.00 = perfectly round
       thinness   width / length of the path (a straight line is ~0)
       movement   max gyro rate and how much the acceleration varies
  3. gives each window a quality SCORE for its own class (1 = textbook) and a
     verdict OK / CHECK (with the reason),
  4. asks its 5 most similar windows which class they are ("looks like ...") -
     a hint when a window resembles another shape more than its own,
  5. draws every class as a grid of small pictures (idle: gyro rate over time;
     the first 0.4 s - the button press - is not counted as movement).

Output in _check/ next to the dataset:
    <class>_check.png   (pages _1, _2 ... if many)    check_summary.csv
With --keep 50 it also writes dataset_50.npz: the 50 best windows of each class
(lowest scores removed; the removed ones are marked in the pictures). The
original dataset.npz is never changed. The new file has the same X and y,
plus orig_index = the window numbers in the original file.

Usage (in the folder with dataset.npz):
    python check_dataset.py                       # check only
    python check_dataset.py --keep 50             # + dataset_50.npz with 50 per class
    python check_dataset.py --drop 12,45,230      # + dataset_clean.npz without these windows
    python check_dataset.py --file other.npz --show
Needs numpy and matplotlib.
"""
import argparse
import collections
import csv
import os
import sys

import numpy as np
import matplotlib

FS = 104.0                       # IMU sample rate [Hz]
ACC_SCALE = 0.000122             # g per LSB   (+-4 g)
GYRO_SCALE = 0.00875             # dps per LSB (+-250 dps)
G = 9.81
ORDER = ["circle", "triangle", "square", "line", "idle"]
COLS, PER_PAGE = 8, 56


# ---------------------------------------------------------------- motion -> path
def active_range(acc, rate, thr=25.0, acc_thr=0.15, pad=5):
    moving = (np.linalg.norm(rate, axis=1) > thr) | (np.abs(np.linalg.norm(acc, axis=1) - 1.0) > acc_thr)
    idx = np.flatnonzero(moving)
    if len(idx) == 0:
        return 0, len(rate) - 1
    return max(idx[0] - pad, 0), min(idx[-1] + pad, len(rate) - 1)


def rotvec_to_mat(w):
    th = np.linalg.norm(w)
    if th < 1e-12:
        return np.eye(3)
    k = w / th
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + np.sin(th) * K + (1 - np.cos(th)) * K @ K


def position(t, acc, rate, lo, hi):
    """Board position (n,3) in cm in the frame of the board at t = 0."""
    dt = np.diff(t)
    still = np.linalg.norm(rate, axis=1) < 8.0
    w = np.radians(rate - (np.median(rate[still], axis=0) if still.sum() >= 20 else 0.0))
    n = len(t)
    Rm = np.zeros((n, 3, 3))
    Rm[0] = np.eye(3)
    for k in range(1, n):
        Rm[k] = Rm[k - 1] @ rotvec_to_mat(0.5 * (w[k - 1] + w[k]) * dt[k - 1])
    a = np.einsum("nij,nj->ni", Rm, acc) * G
    rest = np.zeros(n, bool)
    rest[hi + 1:] = True
    g = a[rest].mean(0) if rest.sum() >= 10 else a.mean(0)
    lin = a - g
    lin[:lo] = 0
    lin[hi + 1:] = 0
    v = np.zeros_like(lin)
    v[1:] = np.cumsum(0.5 * (lin[1:] + lin[:-1]) * dt[:, None], axis=0)
    ramp = np.clip((t - t[lo]) / max(t[hi] - t[lo], 1e-6), 0, 1)[:, None]
    v = v - ramp * v[hi]
    v[hi + 1:] = 0
    p = np.zeros_like(v)
    p[1:] = np.cumsum(0.5 * (v[1:] + v[:-1]) * dt[:, None], axis=0)
    return p * 100.0


# ---------------------------------------------------------------- shape measures
def circle_fit(xy):
    A = np.column_stack([2 * xy[:, 0], 2 * xy[:, 1], np.ones(len(xy))])
    (cx, cy, c), *_ = np.linalg.lstsq(A, (xy ** 2).sum(1), rcond=None)
    d = xy - [cx, cy]
    rad = np.linalg.norm(d, axis=1)
    phi = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    sweep = min(float(np.degrees(phi.max() - phi.min())), 720.0)
    return sweep, float(max(0.0, 1 - rad.std() / max(rad.mean(), 1e-9)))


def corners(xy, k=3, thr=50.0, n=120):
    """Sharp turns: heading change > thr degrees within 2k of n equal steps along the path."""
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(xy, axis=0), axis=1))]
    if d[-1] < 1e-9:
        return 0, np.zeros((0, 2))
    u = np.linspace(0, d[-1], n)
    r = np.column_stack([np.interp(u, d, xy[:, 0]), np.interp(u, d, xy[:, 1])])
    h = np.unwrap(np.arctan2(np.diff(r[:, 1]), np.diff(r[:, 0])))
    turn = np.degrees(np.abs(h[2 * k:] - h[:-2 * k]))
    peaks, i = [], 0
    while i < len(turn):
        if turn[i] > thr:
            j = i
            while j < len(turn) and turn[j] > thr:
                j += 1
            peaks.append(i + int(np.argmax(turn[i:j])) + k)
            i = j
        else:
            i += 1
    return len(peaks), r[peaks]


def analyse(raw):
    t = np.arange(len(raw)) / FS
    acc = raw[:, :3] * ACC_SCALE
    rate = raw[:, 3:] * GYRO_SCALE
    lo, hi = active_range(acc, rate)
    p = position(t, acc, rate, lo, hi)
    seg = p[lo:hi + 1]
    c0 = seg.mean(0)
    _, s, vt = np.linalg.svd(seg - c0, full_matrices=False)
    xy = (seg - c0) @ vt[:2].T
    sweep, roundness = circle_fit(xy)
    nc, cpts = corners(xy)
    return {"xy": xy, "corner_pts": cpts, "corners": nc, "sweep": sweep, "roundness": roundness,
            "thin": float(s[1] / max(s[0], 1e-9)), "size": float(np.ptp(xy, axis=0).max()),
            "gyro_max": float(np.linalg.norm(rate, axis=1).max()),
            "acc_std": float(np.std(np.linalg.norm(acc, axis=1))),
            # for idle: ignore the first 0.4 s (the button press itself)
            "still_gyro_max": float(np.linalg.norm(rate[t >= 0.4], axis=1).max()),
            "still_acc_std": float(np.std(np.linalg.norm(acc[t >= 0.4], axis=1))),
            "gyro_norm": np.linalg.norm(rate, axis=1), "t": t,
            "clipped": int((np.abs(raw[:, 3:]) >= 32600).sum()),
            "move_s": (hi - lo) / FS}


# ---------------------------------------------------------------- per-class judgement
def judge(cls, f):
    """Return (score 0..1, verdict, reason). Score: how good an example of `cls` it is."""
    moved = f["gyro_max"] >= 40 or f["acc_std"] >= 0.025
    c, thin = f["corners"], f["thin"]
    clip = 0.15 if f["clipped"] else 0.0
    if cls == "idle":                         # judged after the button press (t >= 0.4 s)
        gm, sd = f["still_gyro_max"], f["still_acc_std"]
        score = 1 - 0.5 * min(gm / 60, 1) - 0.5 * min(sd / 0.03, 1)
        ok = gm < 40 and sd < 0.02
        return score, ok, "still" if ok else f"moved (gyro {gm:.0f} dps)"
    if not moved:
        return 0.05, False, "hardly moved"
    if cls == "line":
        score = 0.6 * (1 - min(thin / 0.3, 1)) + 0.4 * min(f["acc_std"] / 0.04, 1) - clip
        return score, thin <= 0.3, "straight" if thin <= 0.3 else f"not straight (width {thin:.2f})"
    if thin < 0.2:
        return 0.1, False, "a straight stroke, not a shape"
    if cls == "circle":
        cs = 1.0 if c <= 1 else (0.5 if c == 2 else 0.0)
        score = 0.35 * min(f["sweep"] / 300, 1) + 0.35 * f["roundness"] + 0.3 * cs - clip
        ok = f["sweep"] >= 220 and f["roundness"] >= 0.6 and c <= 2
        return score, ok, f"{f['sweep']:.0f}° round {f['roundness']:.2f}"
    want = {"triangle": ((2, 3), (4,)), "square": ((3, 4), (2, 5))}.get(cls)
    if want is None:                                          # unknown class: no shape rule
        return 0.5, True, ""
    cs = 1.0 if c in want[0] else (0.4 if c in want[1] else 0.0)
    score = 0.7 * cs + 0.3 * min(thin / 0.4, 1) - clip
    return score, c in want[0], f"{c} corners"


def neighbour_vote(feats, labels, k=5):
    F = np.array([[min(f["corners"], 6), f["thin"], f["sweep"] / 360, f["roundness"],
                   np.log1p(f["gyro_max"]), np.log1p(f["acc_std"] * 100), np.log1p(f["size"])] for f in feats])
    Z = (F - F.mean(0)) / np.maximum(F.std(0), 1e-9)
    D = np.linalg.norm(Z[:, None] - Z[None], axis=2)
    np.fill_diagonal(D, np.inf)
    nn = np.argsort(D, axis=1)[:, :k]
    return [collections.Counter(labels[r]).most_common(1)[0][0] for r in nn]


# ---------------------------------------------------------------- drawing
def draw(cls, idx, feats, res, outdir, removed):
    import matplotlib.pyplot as plt
    pages = [idx[k:k + PER_PAGE] for k in range(0, len(idx), PER_PAGE)]
    outs = []
    for pn, page in enumerate(pages, 1):
        rows = int(np.ceil(len(page) / COLS))
        fig, axs = plt.subplots(rows, COLS, figsize=(COLS * 2.0, rows * 2.2 + 0.7), squeeze=False)
        for ax in axs.flat:
            ax.axis("off")
        for ax, i in zip(axs.flat, page):
            f, r = feats[i], res[i]
            if cls == "idle":
                ax.axis("on")
                ax.axvspan(0, 0.4, color="0.85")
                ax.plot(f["t"], f["gyro_norm"], color="tab:blue", lw=0.8)
                ax.set_ylim(0, 150)
                ax.set_xticks([]); ax.tick_params(labelsize=6)
            else:
                xy = f["xy"]
                ax.scatter(xy[:, 0], xy[:, 1], c=np.arange(len(xy)), cmap="viridis", s=2)
                ax.plot(*xy[0], "o", color="tab:green", ms=4)
                if len(f["corner_pts"]):
                    ax.plot(f["corner_pts"][:, 0], f["corner_pts"][:, 1], "x", color="tab:red", ms=6, mew=1.5)
                ax.set_aspect("equal", adjustable="datalim")
            col = "tab:green" if r["ok"] else "tab:red"
            hint = f"  ≈{r['vote']}" if r["vote"] != cls else ""
            ax.set_title(f"#{i} {'OK' if r['ok'] else 'CHECK'} {r['score']:.2f}\n{r['reason']}{hint}"
                         + ("  clip" if f["clipped"] else ""), fontsize=7.5, color=col)
            if i in removed:
                ax.set_facecolor("0.85")
                ax.axis("on"); ax.set_xticks([]); ax.set_yticks([])
                for sp in ax.spines.values():
                    sp.set_color("tab:red"); sp.set_linewidth(2)
                ax.text(0.5, 0.5, "REMOVED", transform=ax.transAxes, ha="center", va="center",
                        color="tab:red", fontsize=11, alpha=0.7, fontweight="bold")
        n_ok = sum(res[i]["ok"] for i in idx)
        what = "gyro rate over 3 s (dps), grey = button press, ignored" if cls == "idle" else "board position, x = detected corner, green dot = start"
        fig.suptitle(f"{cls}: {len(idx)} windows, {n_ok} OK, {len(idx) - n_ok} CHECK"
                     + (f", {len(removed & set(idx))} removed" if removed else "")
                     + f"   [{what}; number = window index, score 1 = textbook]"
                     + (f"   page {pn}/{len(pages)}" if len(pages) > 1 else ""), fontsize=10)
        fig.tight_layout(rect=(0, 0, 1, 0.97))
        out = os.path.join(outdir, f"{cls}_check" + (f"_{pn}" if len(pages) > 1 else "") + ".png")
        fig.savefig(out, dpi=100)
        plt.close(fig)
        outs.append(out)
    return outs


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--file", default="dataset.npz", help="dataset from logger.py (default dataset.npz)")
    ap.add_argument("--keep", type=int, help="write dataset_<N>.npz with the N best windows of each class")
    ap.add_argument("--drop", help="write dataset_clean.npz without these window numbers, e.g. 12,45")
    ap.add_argument("--show", action="store_true", help="open the pictures afterwards")
    a = ap.parse_args()
    matplotlib.use("Agg")

    if not os.path.exists(a.file):
        sys.exit(f"{a.file} not found - run in the folder with dataset.npz or use --file")
    with np.load(a.file) as d:
        X, y = d["X"], d["y"].astype(str)
    print(f"{a.file}: {len(X)} windows of {X.shape[1]} samples - " +
          ", ".join(f"{c} {n}" for c, n in collections.Counter(y.tolist()).items()))

    feats = [analyse(X[i].astype(float)) for i in range(len(X))]
    votes = neighbour_vote(feats, y)
    res = []
    for i in range(len(X)):
        score, ok, reason = judge(y[i], feats[i])
        if votes[i] != y[i]:
            score -= 0.1                                       # resembles another class
        res.append({"score": float(np.clip(score, 0, 1)), "ok": ok, "reason": reason, "vote": votes[i]})

    classes = [c for c in ORDER if c in set(y)] + sorted(set(y) - set(ORDER))
    removed = set()
    if a.keep:
        for c in classes:
            idx = np.flatnonzero(y == c)
            if len(idx) < a.keep:
                print(f"  ! {c}: only {len(idx)} windows, fewer than {a.keep} - all kept")
                continue
            worst = sorted(idx, key=lambda i: res[i]["score"])[:len(idx) - a.keep]
            removed |= set(int(i) for i in worst)
    if a.drop:
        removed |= {int(v) for v in a.drop.replace(" ", "").split(",") if v}

    outdir = os.path.join(os.path.dirname(os.path.abspath(a.file)), "_check")
    os.makedirs(outdir, exist_ok=True)
    pics = []
    for c in classes:
        idx = [int(i) for i in np.flatnonzero(y == c)]
        bad = [i for i in idx if not res[i]["ok"]]
        print(f"\n{c}: {len(idx)} windows, {len(idx) - len(bad)} OK, {len(bad)} CHECK")
        if bad:
            print("  check: " + ", ".join(f"#{i} ({res[i]['reason']})" for i in bad))
        other = [i for i in idx if res[i]["vote"] != c]
        if other:
            print("  look like another class: " + ", ".join(f"#{i}≈{res[i]['vote']}" for i in other))
        rm = sorted(i for i in idx if i in removed)
        if rm:
            print("  removed: " + ", ".join(f"#{i} (score {res[i]['score']:.2f}, {res[i]['reason']})" for i in rm))
        pics += draw(c, idx, feats, res, outdir, removed)

    with open(os.path.join(outdir, "check_summary.csv"), "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["index", "label", "verdict", "score", "reason", "looks_like", "corners", "sweep_deg",
                    "roundness", "thinness", "size_cm", "gyro_max_dps", "acc_std_g", "clipped_samples", "kept"])
        for i, (f, r) in enumerate(zip(feats, res)):
            w.writerow([i, y[i], "OK" if r["ok"] else "CHECK", f"{r['score']:.3f}", r["reason"], r["vote"],
                        f["corners"], f"{f['sweep']:.0f}", f"{f['roundness']:.2f}", f"{f['thin']:.2f}",
                        f"{f['size']:.0f}", f"{f['gyro_max']:.0f}", f"{f['acc_std']:.3f}", f["clipped"],
                        int(i not in removed)])
    print(f"\npictures and check_summary.csv in {outdir}")

    if removed:
        keep = np.array([i for i in range(len(X)) if i not in removed])
        name = f"dataset_{a.keep}.npz" if a.keep and not a.drop else "dataset_clean.npz"
        out = os.path.join(os.path.dirname(os.path.abspath(a.file)), name)
        np.savez_compressed(out, X=X[keep], y=y[keep], orig_index=keep)
        print(f"wrote {out}: {len(keep)} windows - " +
              ", ".join(f"{c} {n}" for c, n in collections.Counter(y[keep].tolist()).items())
              + f"   ({a.file} is unchanged)")
    if a.show:
        for p in pics:
            os.startfile(p) if hasattr(os, "startfile") else None


if __name__ == "__main__":
    main()
