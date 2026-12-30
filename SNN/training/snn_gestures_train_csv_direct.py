#!/usr/bin/env python3
"""
SNN training for IMU gestures - Mini Project, Embedded Systems 2026 (SDU).
Version: reads the .csv AND .npz files in ROOT (one row / one X[i] = one recording)

Based on the professor's SNN lab code (snn_mlp.py, our Assignment 2 copy
snn_mlp_train_Assignment_2.py). Same structure, same CableSNNMLP, same spike
penalty, same fpga_weights.h export, 70/15/15 train/val/test split.

REMOVED: all image preprocessing (cv2, resize, Sobel, ON/OFF, P90, 5x5 grid).
ADDED:   reading IMU recordings + normalization + an input layer of
         6 LIF neurons (one per axis, ONE threshold each).

    recording [T x 6]  (ax, ay, az in g  |  gx, gy, gz in deg/s)
      -> normalization per channel (numbers from the TRAIN split only)
      -> 6 input LIF:  I = gain * x_norm (+ bias),  spike if U > 1
      -> fc1 -> 64 LIF -> fc2 -> 32 LIF -> fc3 -> 5 LIF
      -> class = argmax of the output membrane averaged over the T steps
"""

from pathlib import Path
import numpy as np
import matplotlib
import matplotlib.pyplot as plt
import json
import csv

import torch
import torch.nn as nn
from torch.utils.data import Dataset, DataLoader
from sklearn.model_selection import train_test_split

import snntorch as snn
from snntorch import surrogate
from tqdm import tqdm


# ROOT can be a folder (reads every .csv in it), one .csv file, or a list of .csv files.
# Every row must belong to one of CLASS_FOLDERS (column "label_name").
# (repo copy: was the author's own training_data folder, which held augmented_lowercase.npz)
ROOT = Path(__file__).resolve().parents[2] / "Dataset" / "augmented_lowercase.npz"
# ROOT = [Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\circle_synth.csv"),
#         Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\square_synth.csv")]

CLASS_FOLDERS = [
    "circle",
    "square",
    "triangle",
    "line",
    "idle",
]

CHANNELS = ["ax", "ay", "az", "gx", "gy", "gz"]
N_CHANNELS = len(CHANNELS)
N_FEATURES = N_CHANNELS          # 6 values per time step -> 6 input LIF

DATA_FORMAT = "csv+npz"
T = 310                          # SNN time steps per recording (every recording is resampled to T)
FS = T / 3.0                     # T steps in 3 s  (T = 100 -> 33.3 Hz, T = 310 -> 103.3 Hz)
CSV_POINTS = 100                 # samples per row in the .csv files (s000 ... s099)
NPZ_KEYS = ("X", "y")            # .npz: X = [N, samples, 6] (e.g. 310 raw counts), y = [N] class names
DROP_DUPLICATES = True           # remove recordings that are exact copies (augmented files have many)

# ---- normalization (fitted on the TRAIN split only, saved for the board)
NORMALIZATION = "zscore"         # "zscore", "minmax" or "zshift"
Z_RANGE = 3.0                    # only for "zshift": clip((z + 3) / 6, 0, 1)

# ---- the input LIF neurons (one threshold each)
INPUT_LIF = 6                    # 6  = one LIF per axis (gets the value as it is)
                                 # 12 = two LIF per axis: ON gets max(x,0), OFF gets max(-x,0)
DIRECT_INPUT = True              # teammate: z-score values go straight into fc1 (no input LIF)
TWO_THRESHOLDS = False           # only with INPUT_LIF = 6: each input LIF has +1 and -1 thresholds
                                 # and sends spike +1 (U > +1), -1 (U < -1) or 0
N_INPUT_LIF = INPUT_LIF
INPUT_GAIN = 1.0                 # input current = INPUT_GAIN * x_norm (+ bias)
LEARN_INPUT_GAIN = False         # True: each input LIF learns its own gain + bias
LIF_THRESHOLD = 1.0              # same threshold for every LIF (= 128 in the HLS)
BETA = 115 / 128                 # = 0.8984, EXACTLY what the HLS does ((mem*115)>>7)

HIDDEN1 = 64                     # professor's original sizes
HIDDEN2 = 32

MODEL_TYPE = "snn"               # "snn" or "mlp" (non-spiking baseline, as in the lab)

BATCH_SIZE = 64                  # 32 like the professor's lab (faster with thousands of recordings)
EPOCHS = 60
LR = 1e-3
SEED = 42
VAL_FRACTION = 0.15              # 70 / 15 / 15 split: train / validation / test
TEST_FRACTION = 0.15             # test is used ONCE, at the very end

SPIKE_PENALTY_WEIGHT = 1e-6
EARLY_EXIT_CONFIDENCE = None     # None = always run all T steps (a gesture needs the whole window)
SHOW_PLOTS = False               # True = plt.show() like the professor's code (blocks until closed)

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"

OUT_DIR = Path(__file__).resolve().parent / "output"   # (repo copy: was an absolute path on the author's PC)

MODELS_DIR = OUT_DIR / "models"
PLOTS_DIR = OUT_DIR / "plots"
REPORTS_DIR = OUT_DIR / "reports"

for d in [MODELS_DIR, PLOTS_DIR, REPORTS_DIR]:
    d.mkdir(parents=True, exist_ok=True)


FEATURE_TYPE_NAME = f"imu_6ch_{N_INPUT_LIF}_input_lif" + ("_two_thresholds" if TWO_THRESHOLDS else "")
ARCHITECTURE_NAME = (
    f"{MODEL_TYPE.upper()} [T={T}, {N_INPUT_LIF} input LIF"
    f"{' with 2 thresholds (+1/-1)' if TWO_THRESHOLDS else ''}] -> {HIDDEN1} -> {HIDDEN2} "
    f"-> {len(CLASS_FOLDERS)} with LIF3"
)


# =============================================================================
# 1. Reading the recordings  (this is the only part that differs between the
#    bin / csv / png versions of this script)
# =============================================================================
# Two kinds of files are read from ROOT (folder, one file, or a list):
#
# .csv  one row per recording (one button press), written by imu_labeler.py
#       file, label, label_name, s000_ax, s000_ay, s000_az, s000_gx, s000_gy, s000_gz, s001_ax, ...
#       100 samples, ax/ay/az in g, gx/gy/gz in deg/s. Class = "label_name" column.
#
# .npz  written by logger.py (and augmentation scripts)
#       X = [N, samples, 6] int16 raw sensor counts (ax, ay, az, gx, gy, gz), e.g. 310 samples
#       y = [N] class names ("circle", "square", ...)
#       Every recording is resampled (linear interpolation) to T steps over the
#       same 3 s, so .npz and .csv recordings give the network the same input size.
#
# NOTE: .csv (g, deg/s) and .npz (raw counts) use DIFFERENT units. Do not mix them in
# one training run - the script warns if it finds both.
CSV_DATA = {}      # recording name -> array [T, 6]


def resample_to_T(x, n_out=None):
    """[n_in, 6] -> [T, 6] by linear interpolation over the same time span."""
    n_out = T if n_out is None else n_out
    n_in = x.shape[0]
    if n_in == n_out:
        return x.astype(np.float32)
    src = np.linspace(0, n_in - 1, n_out)
    return np.stack([np.interp(src, np.arange(n_in), x[:, c]) for c in range(x.shape[1])],
                    axis=1).astype(np.float32)


def _data_files(root):
    roots = root if isinstance(root, (list, tuple)) else [root]
    files = []
    for r in roots:
        r = Path(r)
        if r.suffix.lower() in (".csv", ".npz"):
            files.append(r)
        else:
            files += sorted(r.glob("*.csv")) + sorted(r.glob("*.npz"))
    return files


def list_recordings(root, class_folders):
    samples = []
    counts = {c: 0 for c in class_folders}
    kinds = set()
    seen = set()
    n_dupes = 0

    def add(key, x, cname):
        nonlocal n_dupes
        if DROP_DUPLICATES:
            h = hash(x.tobytes())
            if h in seen:
                n_dupes += 1
                return
            seen.add(h)
        CSV_DATA[key] = x
        samples.append((key, class_folders.index(cname)))
        counts[cname] += 1

    for path in _data_files(root):
        if not path.exists():
            print("Missing file:", path)
            continue

        if path.suffix.lower() == ".csv":
            kinds.add("csv")
            with open(path, newline="") as f:
                reader = csv.reader(f)
                header = next(reader)
                cols = [header.index(f"s{s:03d}_{ch}") for s in range(CSV_POINTS) for ch in CHANNELS]
                name_col = header.index("label_name")
                file_col = header.index("file")
                for row in reader:
                    cname = row[name_col].strip().lower()
                    if cname not in class_folders:
                        print(f"Skipping unknown class '{cname}' in {path.name}")
                        continue
                    x = np.array([float(row[c]) for c in cols],
                                 dtype=np.float32).reshape(CSV_POINTS, N_CHANNELS)
                    add(Path(row[file_col]).stem, resample_to_T(x), cname)

        else:  # .npz
            kinds.add("npz")
            with np.load(path, allow_pickle=False) as d:
                X, y = d[NPZ_KEYS[0]], d[NPZ_KEYS[1]]
            print(f"{path.name}: X {X.shape} {X.dtype}, {len(y)} labels")
            for i in range(len(X)):
                cname = str(y[i]).strip().lower()
                if cname not in class_folders:
                    print(f"Skipping unknown class '{cname}' in {path.name}")
                    continue
                add(f"{path.stem}_{i:05d}", resample_to_T(X[i].astype(np.float32)), cname)

    if len(kinds) > 1:
        print("WARNING: found BOTH .csv (g, deg/s) and .npz (raw counts) files - different units!")
        print("WARNING: train on one kind only (move the other files to a subfolder).")
    if n_dupes:
        print(f"Removed {n_dupes} exact duplicate recordings")

    samples.sort(key=lambda s: (s[1], s[0]))   # fixed order -> same split every run
    for label, cname in enumerate(class_folders):
        print(f"{cname}: label {label}, recordings={counts[cname]}")
    return samples


def load_recording(key):
    """One recording (by name) -> array [T, 6] (ax, ay, az, gx, gy, gz)."""
    return CSV_DATA[key]


# =============================================================================
# 2. Normalization (replaces the professor's image preprocessing)
# =============================================================================
def fit_normalization(windows):
    """Per-channel numbers from the TRAIN recordings only."""
    allx = np.concatenate(windows, axis=0)
    return {
        "mean": allx.mean(axis=0),
        "std": allx.std(axis=0) + 1e-6,
        "min": allx.min(axis=0),
        "max": allx.max(axis=0) + 1e-6,
    }


def normalize(x, stats):
    if NORMALIZATION == "zscore":
        return (x - stats["mean"]) / stats["std"]
    if NORMALIZATION == "minmax":
        return np.clip((x - stats["min"]) / (stats["max"] - stats["min"]), 0.0, 1.0)
    if NORMALIZATION == "zshift":
        z = (x - stats["mean"]) / stats["std"]
        return np.clip((z + Z_RANGE) / (2 * Z_RANGE), 0.0, 1.0)
    raise ValueError("NORMALIZATION must be 'zscore', 'minmax' or 'zshift'")


def split_on_off(x):
    """[T, 6] -> [T, 12] as ch0_ON, ch0_OFF, ch1_ON, ch1_OFF, ...  (only for INPUT_LIF = 12)"""
    out = np.empty((x.shape[0], 2 * x.shape[1]), dtype=np.float32)
    out[:, 0::2] = np.maximum(x, 0)
    out[:, 1::2] = np.maximum(-x, 0)
    return out


def input_lif_labels():
    if N_INPUT_LIF == 12:
        return [f"{c} {p}" for c in CHANNELS for p in ("ON", "OFF")]
    return CHANNELS


def input_lif_spikes(x_norm, gain=INPUT_GAIN, bias=0.0):
    """The input LIF in numpy - same rule as the model, used for plots/JSON."""
    if N_INPUT_LIF == 12:
        x_norm = split_on_off(x_norm)
    mem = np.zeros(x_norm.shape[1])
    spikes = np.zeros_like(x_norm)
    prev = np.zeros(x_norm.shape[1])
    for t in range(x_norm.shape[0]):
        mem = BETA * mem + gain * x_norm[t] + bias - prev * LIF_THRESHOLD   # delayed reset (snnTorch/HLS)
        if TWO_THRESHOLDS:
            spikes[t] = (mem > LIF_THRESHOLD).astype(float) - (mem < -LIF_THRESHOLD).astype(float)
        else:
            spikes[t] = mem > LIF_THRESHOLD
        prev = spikes[t]
    return spikes


# =============================================================================
# 3. Datasets (same names as in the professor's code)
# =============================================================================
class CableDataset(Dataset):
    """Holds the list of recordings: self.samples = [(source, label), ...]"""

    def __init__(self, root, class_folders):
        self.samples = list_recordings(root, class_folders)
        print("Total samples:", len(self.samples))

    def __len__(self):
        return len(self.samples)

    def __getitem__(self, idx):
        source, label = self.samples[idx]
        x = torch.from_numpy(load_recording(source)).float()
        return x, torch.tensor(label, dtype=torch.long)


class CachedFeatureDataset(Dataset):
    """Loads + normalizes every recording once and keeps it in RAM."""

    def __init__(self, base_dataset, indices, stats, name="dataset"):
        self.X, self.Y, self.samples = [], [], []
        print(f"\nPrecomputing {name} inputs into RAM...")
        for idx in tqdm(indices, desc=f"Caching {name}", unit="rec"):
            source, label = base_dataset.samples[idx]
            self.X.append(normalize(load_recording(source), stats))
            self.Y.append(label)
            self.samples.append((source, label))
        self.X = np.asarray(self.X, dtype=np.float32)
        self.Y = np.asarray(self.Y, dtype=np.int64)
        print(f"{name} cached X shape:", self.X.shape)   # [recordings, T, 6]
        print(f"{name} cached Y shape:", self.Y.shape)

    def __len__(self):
        return len(self.Y)

    def __getitem__(self, idx):
        return (torch.from_numpy(self.X[idx]).float(),
                torch.tensor(self.Y[idx], dtype=torch.long))


# =============================================================================
# 4. Visualization (replaces the Sobel ON/OFF timeline plots)
# =============================================================================
def show_or_close():
    if SHOW_PLOTS:
        plt.show()
    plt.close()


def save_input_spikes_json(spikes, label, source, save_path):
    data = {
        "class_name": CLASS_FOLDERS[label],
        "source": str(source),
        "T": int(T),
        "input_lif": input_lif_labels(),
        "input_spikes": spikes.astype(int).T.tolist(),        # [6 or 12][T]
        "spikes_per_input_lif": dict(zip(input_lif_labels(), np.abs(spikes).sum(axis=0).astype(int).tolist())),
        "total_spikes": int(np.abs(spikes).sum()),
    }
    with open(save_path, "w") as f:
        json.dump(data, f, indent=2)
    print("Saved input spike JSON:", save_path)


def visualize_one_recording_per_class(dataset, stats):
    seen = set()
    for source, label in dataset.samples:
        if label in seen:
            continue
        seen.add(label)
        raw = load_recording(source)
        x_norm = normalize(raw, stats)
        spikes = input_lif_spikes(x_norm)
        name = CLASS_FOLDERS[label]

        save_input_spikes_json(spikes, label, source, REPORTS_DIR / f"{name}_input_spikes.json")

        t = np.arange(T) / FS
        fig, axes = plt.subplots(4, 1, figsize=(10, 11))
        fig.suptitle(f"Class: {name} | {Path(str(source)).name} | norm={NORMALIZATION}", fontsize=11)
        for c in range(3):
            axes[0].plot(t, raw[:, c], label=CHANNELS[c])
        axes[0].set_ylabel("accel [g]")
        axes[0].legend(ncol=3, fontsize=8)
        for c in range(3, 6):
            axes[1].plot(t, raw[:, c], label=CHANNELS[c])
        axes[1].set_ylabel("gyro [deg/s]")
        axes[1].legend(ncol=3, fontsize=8)
        for c in range(N_CHANNELS):
            axes[2].plot(t, x_norm[:, c], label=CHANNELS[c])
        axes[2].set_ylabel(f"{NORMALIZATION}")
        axes[2].set_title(f"Input of the {N_INPUT_LIF} input LIF (after normalization"
                          + (", then split ON/OFF)" if N_INPUT_LIF == 12 else ")"))
        axes[2].legend(ncol=6, fontsize=8)
        axes[3].imshow(spikes.T, aspect="auto", cmap="bwr_r" if TWO_THRESHOLDS else "Greys",
                       vmin=-1 if TWO_THRESHOLDS else 0, vmax=1, interpolation="nearest",
                       extent=[0, T, N_INPUT_LIF - 0.5, -0.5])
        axes[3].set_yticks(range(N_INPUT_LIF), input_lif_labels(), fontsize=7)
        axes[3].set_xlabel("time step")
        axes[3].set_title(f"Spikes of the {N_INPUT_LIF} input LIF (gain={INPUT_GAIN}, threshold={LIF_THRESHOLD}) "
                          f"- total {int(np.abs(spikes).sum())}"
                          + (" (red = +1, blue = -1)" if TWO_THRESHOLDS else ""))
        plt.tight_layout(rect=[0, 0, 1, 0.96])
        save_path = PLOTS_DIR / f"{name}_input_lif.png"
        plt.savefig(save_path, dpi=150, bbox_inches="tight")
        show_or_close()
        print(f"Saved visualization for class '{name}' ->", save_path)


# =============================================================================
# 5. Models (professor's CableMLP and CableSNNMLP + the 6 input LIF)
# =============================================================================
class CableMLP(nn.Module):
    def __init__(self, input_size=N_FEATURES * T, num_classes=len(CLASS_FOLDERS)):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(input_size, HIDDEN1), nn.ReLU(),
            nn.Linear(HIDDEN1, HIDDEN2), nn.ReLU(),
            nn.Linear(HIDDEN2, num_classes),
        )

    def forward(self, x, return_spike_stats=False, early_exit=False, confidence_threshold=0.90):
        x = x.reshape(x.size(0), -1)
        logits = self.net(x)
        if return_spike_stats:
            zeros = torch.zeros(x.size(0), device=x.device)
            return logits, {"layer0": zeros, "layer1": zeros, "layer2": zeros, "layer3": zeros}, 1
        return logits


class CableSNNMLP(nn.Module):
    def __init__(self, input_size=N_FEATURES, hidden1=HIDDEN1, hidden2=HIDDEN2,
                 num_classes=len(CLASS_FOLDERS), beta=BETA):
        super().__init__()
        spike_grad = surrogate.fast_sigmoid()

        # NEW: input LIF neurons. No weights between axes: each one only gets its own
        # value (times its gain, plus its bias).
        #   INPUT_LIF = 6 : one LIF per axis
        #   INPUT_LIF = 12: two LIF per axis, ON = max(x,0), OFF = max(-x,0)
        #                   so the negative half of a signal also makes spikes
        self.n_in = N_INPUT_LIF
        self.in_gain = nn.Parameter(torch.full((self.n_in,), float(INPUT_GAIN)),
                                    requires_grad=LEARN_INPUT_GAIN)
        self.in_bias = nn.Parameter(torch.zeros(self.n_in), requires_grad=LEARN_INPUT_GAIN)
        self.lif0 = snn.Leaky(beta=beta, threshold=LIF_THRESHOLD, spike_grad=spike_grad)
        # For TWO_THRESHOLDS the input layer does not use snn.Leaky (it has only one
        # threshold); it uses the same surrogate function twice, see two_threshold_step().
        self.spike_grad = spike_grad
        self.beta = beta

        # Professor's layers
        self.fc1 = nn.Linear(self.n_in, hidden1)
        self.lif1 = snn.Leaky(beta=beta, threshold=LIF_THRESHOLD, spike_grad=spike_grad)
        self.fc2 = nn.Linear(hidden1, hidden2)
        self.lif2 = snn.Leaky(beta=beta, threshold=LIF_THRESHOLD, spike_grad=spike_grad)
        self.fc3 = nn.Linear(hidden2, num_classes)
        self.lif3 = snn.Leaky(beta=beta, threshold=LIF_THRESHOLD, spike_grad=spike_grad)

    def forward(self, x, return_spike_stats=False, early_exit=False, confidence_threshold=0.90):
        # membranes start at 0 once per recording (one button press)
        mem0 = self.lif0.init_leaky()
        spk0 = torch.zeros(x.size(0), self.n_in, device=x.device)
        if TWO_THRESHOLDS:
            mem0 = torch.zeros(x.size(0), self.n_in, device=x.device)   # own neuron: start at U = 0
        mem1 = self.lif1.init_leaky()
        mem2 = self.lif2.init_leaky()
        mem3 = self.lif3.init_leaky()

        logits_sum = 0
        steps_used = 0
        layer_spikes = {k: torch.zeros(x.size(0), device=x.device)
                        for k in ("layer0", "layer1", "layer2", "layer3")}

        T_steps = x.size(1)
        for t in range(T_steps):
            xt = x[:, t, :]                                       # one IMU sample (6 values)
            if self.n_in == 12:                                   # ch0_ON, ch0_OFF, ch1_ON, ...
                xt = torch.stack([torch.relu(xt), torch.relu(-xt)], dim=2).reshape(xt.size(0), 12)
            cur0 = self.in_gain * xt + self.in_bias
            if TWO_THRESHOLDS:
                spk0, mem0 = self.two_threshold_step(cur0, mem0, spk0)   # spikes +1 / 0 / -1
            else:
                spk0, mem0 = self.lif0(cur0, mem0)                # input LIF -> spikes 0/1

            cur1 = self.fc1(xt if DIRECT_INPUT else spk0)          # DIRECT: value x weight
            spk1, mem1 = self.lif1(cur1, mem1)
            cur2 = self.fc2(spk1)
            spk2, mem2 = self.lif2(cur2, mem2)
            cur3 = self.fc3(spk2)
            spk3, mem3 = self.lif3(cur3, mem3)

            # Train using the output membrane potential as class score (professor's readout)
            logits_sum += mem3
            steps_used += 1

            if not DIRECT_INPUT:
                layer_spikes["layer0"] += spk0.abs().sum(dim=1)
            layer_spikes["layer1"] += spk1.sum(dim=1)
            layer_spikes["layer2"] += spk2.sum(dim=1)
            layer_spikes["layer3"] += spk3.sum(dim=1)

            if early_exit and confidence_threshold is not None:
                probs = torch.softmax(logits_sum / steps_used, dim=1)
                if torch.all(probs.max(dim=1).values >= confidence_threshold):
                    break

        logits_avg = logits_sum / steps_used
        if return_spike_stats:
            return logits_avg, layer_spikes, steps_used
        return logits_avg

    def two_threshold_step(self, cur, mem, spk_prev):
        """LIF with two thresholds (+1 and -1), same rules as snn.Leaky otherwise:
             U[t] = beta * U[t-1] + I[t] - spk[t-1] * threshold     (delayed reset, like snnTorch)
             spike = +1 if U > +threshold,  -1 if U < -threshold,  else 0
           spike_grad is snnTorch's surrogate (step forward, smooth slope backward),
           used once for each threshold."""
        mem = self.beta * mem + cur - spk_prev.detach() * LIF_THRESHOLD
        spk = self.spike_grad(mem - LIF_THRESHOLD) - self.spike_grad(-mem - LIF_THRESHOLD)
        return spk, mem


# =============================================================================
# 6. Plots and export (professor's functions, extended for the input layer)
# =============================================================================
def plot_accuracy(train_accs, val_accs, save_path=None):
    epochs = np.arange(1, len(train_accs) + 1)
    plt.figure(figsize=(8, 5))
    plt.plot(epochs, train_accs, marker="o", linewidth=2, label="Train Accuracy")
    plt.plot(epochs, val_accs, marker="o", linewidth=2, label="Validation Accuracy")
    plt.xlabel("Epoch")
    plt.ylabel("Accuracy")
    plt.title(f"{MODEL_TYPE.upper()} IMU gestures accuracy\nT={T}, {N_CHANNELS} input LIF, "
              f"norm={NORMALIZATION}")
    plt.grid(True)
    plt.legend()
    plt.tight_layout()
    if save_path is not None:
        plt.savefig(save_path, dpi=200)
    show_or_close()


def plot_confusion(cm, save_path, title):
    plt.figure(figsize=(6, 5))
    plt.imshow(cm, cmap="Blues")
    plt.xticks(range(len(CLASS_FOLDERS)), CLASS_FOLDERS, rotation=45)
    plt.yticks(range(len(CLASS_FOLDERS)), CLASS_FOLDERS)
    for i in range(cm.shape[0]):
        for j in range(cm.shape[1]):
            plt.text(j, i, cm[i, j], ha="center", va="center")
    plt.xlabel("Predicted")
    plt.ylabel("True")
    plt.title(title)
    plt.tight_layout()
    plt.savefig(save_path, dpi=200)
    show_or_close()


def export_fpga_weights(model, save_dir, stats, scale=128):
    save_dir.mkdir(parents=True, exist_ok=True)

    def q_int16(arr):
        return np.round(arr * scale).astype(np.int16)

    if MODEL_TYPE == "snn":
        layers = {
            "in_gain": model.in_gain.detach().cpu().numpy(),
            "in_bias": model.in_bias.detach().cpu().numpy(),
            "fc1_w": model.fc1.weight.detach().cpu().numpy(),
            "fc1_b": model.fc1.bias.detach().cpu().numpy(),
            "fc2_w": model.fc2.weight.detach().cpu().numpy(),
            "fc2_b": model.fc2.bias.detach().cpu().numpy(),
            "fc3_w": model.fc3.weight.detach().cpu().numpy(),
            "fc3_b": model.fc3.bias.detach().cpu().numpy(),
        }
    else:
        layers = {
            "mlp_fc1_w": model.net[0].weight.detach().cpu().numpy(),
            "mlp_fc1_b": model.net[0].bias.detach().cpu().numpy(),
            "mlp_fc2_w": model.net[2].weight.detach().cpu().numpy(),
            "mlp_fc2_b": model.net[2].bias.detach().cpu().numpy(),
            "mlp_fc3_w": model.net[4].weight.detach().cpu().numpy(),
            "mlp_fc3_b": model.net[4].bias.detach().cpu().numpy(),
        }

    for name, arr in layers.items():
        np.save(save_dir / f"{name}_float.npy", arr)
        np.save(save_dir / f"{name}_int16.npy", q_int16(arr))

    header_path = save_dir / "fpga_weights.h"
    with open(header_path, "w") as f:
        f.write("#ifndef FPGA_WEIGHTS_H\n#define FPGA_WEIGHTS_H\n\n#include <stdint.h>\n\n")
        f.write(f"#define WEIGHT_SCALE {scale}\n")
        f.write(f"#define T_STEPS {T}\n")
        f.write(f"#define N_CHANNELS {N_CHANNELS}\n")
        f.write(f"#define N_FEATURES {N_FEATURES}      /* values per step sent to the IP */\n")
        f.write(f"#define N_INPUT_LIF {N_INPUT_LIF}    /* 12 = ON/OFF per axis: ON=max(x,0), OFF=max(-x,0) */\n")
        f.write(f"#define INPUT_DIRECT {int(DIRECT_INPUT)}   /* 1: fc1 gets round(z*128) and MULTIPLIES (no input LIF) */\n")
        f.write(f"#define INPUT_TWO_THRESHOLDS {int(TWO_THRESHOLDS)}   /* 1: input spikes are +1/0/-1 (fc1 adds or subtracts w) */\n")
        f.write(f"#define HIDDEN1 {HIDDEN1}\n")
        f.write(f"#define HIDDEN2 {HIDDEN2}\n")
        f.write(f"#define NUM_CLASSES {len(CLASS_FOLDERS)}\n\n")
        f.write(f"/* Normalization: {NORMALIZATION}, fitted on the training split.\n")
        f.write("   The board must apply the SAME numbers before sending x_norm*128 to the IP. */\n")
        for key in ("mean", "std", "min", "max"):
            vals = ", ".join(f"{v:.6f}f" for v in stats[key])
            f.write(f"static const float norm_{key}[{N_CHANNELS}] = {{{vals}}};\n")
        f.write("\n")
        for name, arr in layers.items():
            q = q_int16(arr)
            if q.ndim == 2:
                rows, cols = q.shape
                f.write(f"static const int16_t {name}[{rows}][{cols}] = {{\n")
                for r in range(rows):
                    f.write("    {" + ", ".join(str(int(v)) for v in q[r]) + "},\n")
                f.write("};\n\n")
            else:
                f.write(f"static const int16_t {name}[{q.shape[0]}] = {{"
                        + ", ".join(str(int(v)) for v in q) + "};\n\n")
        f.write("#endif\n")

    print("Saved FPGA weights to:", save_dir)
    print("Saved FPGA C header:", header_path)


def export_test_features(val_set, save_dir, scale=128):
    """TEST recordings as .txt (T rows x 6 ints = round(x_norm*128))
    for the HLS C-simulation and the UART replay - same idea as
    make_test_features_Assignment_2.py."""
    for i, (source, label) in enumerate(val_set.samples):
        d = save_dir / CLASS_FOLDERS[label]
        d.mkdir(parents=True, exist_ok=True)
        stem = Path(str(source)).stem
        q = np.clip(np.round(val_set.X[i] * scale), -32768, 32767).astype(np.int32)
        np.savetxt(d / f"{stem}.txt", q, fmt="%d")
    print("Saved test features for HLS to:", save_dir)


def save_outputs(model, optimizer, train_accs, val_accs, train_losses, avg_val_steps_list,
                 stats, test_set, test_acc, cm_test):
    history = {
        "model_type": MODEL_TYPE, "feature_type": FEATURE_TYPE_NAME,
        "data_format": DATA_FORMAT, "channels": CHANNELS, "fs_hz": FS,
        "input_shape": [T, N_FEATURES], "train_acc": train_accs, "val_acc": val_accs,
        "train_ce_loss": train_losses, "avg_val_steps": avg_val_steps_list, "T": T,
        "architecture": ARCHITECTURE_NAME, "spike_penalty_weight": SPIKE_PENALTY_WEIGHT,
        "normalization": NORMALIZATION, "input_gain": INPUT_GAIN,
        "learn_input_gain": LEARN_INPUT_GAIN, "lif_threshold": LIF_THRESHOLD, "beta": BETA,
        "input_lif": N_INPUT_LIF, "two_thresholds": TWO_THRESHOLDS,
        "norm_stats": {k: v.tolist() for k, v in stats.items()},
        "spike_penalty_layers": ["lif0", "lif1", "lif2", "lif3"],
        "test_acc": test_acc, "test_confusion": cm_test.tolist(),
        "split": {"train": 1 - VAL_FRACTION - TEST_FRACTION, "val": VAL_FRACTION, "test": TEST_FRACTION},
    }
    with open(REPORTS_DIR / "history.json", "w") as f:
        json.dump(history, f, indent=2)

    with open(REPORTS_DIR / "history.csv", "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["epoch", "train_ce_loss", "train_acc", "val_acc", "avg_val_steps"])
        for i, row in enumerate(zip(train_losses, train_accs, val_accs, avg_val_steps_list), 1):
            writer.writerow([i, *row])

    with open(OUT_DIR / "run_info.txt", "w") as f:
        for k in ["ROOT", "DATA_FORMAT", "CLASS_FOLDERS", "CHANNELS", "FS", "T", "NORMALIZATION",
                  "Z_RANGE", "INPUT_LIF", "TWO_THRESHOLDS", "INPUT_GAIN", "LEARN_INPUT_GAIN", "LIF_THRESHOLD", "BETA", "HIDDEN1",
                  "HIDDEN2", "MODEL_TYPE", "BATCH_SIZE", "EPOCHS", "LR", "SEED", "VAL_FRACTION", "TEST_FRACTION",
                  "SPIKE_PENALTY_WEIGHT", "EARLY_EXIT_CONFIDENCE", "ARCHITECTURE_NAME", "DEVICE"]:
            f.write(f"{k.lower()}={globals()[k]}\n")

    torch.save(model.state_dict(), MODELS_DIR / "snn_mlp_dict.pt")
    torch.save({
        "model_state_dict": model.state_dict(),
        "optimizer_state_dict": optimizer.state_dict(),
        "class_folders": CLASS_FOLDERS, "channels": CHANNELS, "T": T,
        "norm_stats": {k: v.tolist() for k, v in stats.items()},
        "architecture": ARCHITECTURE_NAME, "train_accs": train_accs, "val_accs": val_accs,
    }, MODELS_DIR / "snn_mlp_checkpoint.pt")

    export_fpga_weights(model, MODELS_DIR / "fpga_export", stats, scale=128)
    export_test_features(test_set, OUT_DIR / "test_features", scale=128)
    print("\nSaved outputs to:", OUT_DIR)


# =============================================================================
# 7. Training (professor's loop)
# =============================================================================
def train():
    torch.manual_seed(SEED)
    np.random.seed(SEED)

    dataset_full = CableDataset(ROOT, CLASS_FOLDERS)
    if len(dataset_full) == 0:
        raise RuntimeError("No samples found.")

    all_indices = np.arange(len(dataset_full))
    all_labels = np.array([label for _, label in dataset_full.samples])

    present = sorted(set(all_labels.tolist()))
    if len(present) < 2:
        raise RuntimeError(
            f"Only {len(present)} class found ({[CLASS_FOLDERS[i] for i in present]}). "
            "The network needs at least 2 classes to learn something - add more data to ROOT.")
    missing = [c for i, c in enumerate(CLASS_FOLDERS) if i not in present]
    if missing:
        print("WARNING: no recordings for:", missing, "- the network can never predict them right now.")

    # one file / row = one button press, so this split never puts the same
    # recording in train and val
    # 70 / 15 / 15: first cut off the test set, then split the rest into train / val
    try:
        trainval_indices, test_indices = train_test_split(
            all_indices, test_size=TEST_FRACTION, stratify=all_labels, random_state=SEED)
        train_indices, val_indices = train_test_split(
            trainval_indices, test_size=VAL_FRACTION / (1 - TEST_FRACTION),
            stratify=all_labels[trainval_indices], random_state=SEED)
    except ValueError as e:
        # too few recordings to put every class in every split
        print("WARNING: stratified split not possible -", e)
        print("WARNING: using a random split instead - collect more recordings per class!")
        trainval_indices, test_indices = train_test_split(
            all_indices, test_size=TEST_FRACTION, random_state=SEED)
        train_indices, val_indices = train_test_split(
            trainval_indices, test_size=VAL_FRACTION / (1 - TEST_FRACTION), random_state=SEED)

    print("Train samples:", len(train_indices))
    print("Val samples:", len(val_indices))
    print("Test samples:", len(test_indices))
    for name, idx in (("train", train_indices), ("val", val_indices), ("test", test_indices)):
        counts = np.bincount(all_labels[idx], minlength=len(CLASS_FOLDERS))
        print(f"  {name:5s}: " + ", ".join(f"{c}={n}" for c, n in zip(CLASS_FOLDERS, counts)))

    # normalization numbers from the TRAIN split only
    stats = fit_normalization([load_recording(dataset_full.samples[i][0]) for i in train_indices])
    print("Normalization:", NORMALIZATION)
    for k in ("mean", "std"):
        print(f"  {k}: " + ", ".join(f"{c}={v:.3f}" for c, v in zip(CHANNELS, stats[k])))

    visualize_one_recording_per_class(dataset_full, stats)

    train_set = CachedFeatureDataset(dataset_full, train_indices, stats, name="train")
    val_set = CachedFeatureDataset(dataset_full, val_indices, stats, name="val")
    test_set = CachedFeatureDataset(dataset_full, test_indices, stats, name="test")

    train_loader = DataLoader(train_set, batch_size=BATCH_SIZE, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_set, batch_size=BATCH_SIZE, shuffle=False, num_workers=0)
    test_loader = DataLoader(test_set, batch_size=BATCH_SIZE, shuffle=False, num_workers=0)

    if MODEL_TYPE == "snn":
        model = CableSNNMLP(input_size=N_FEATURES, num_classes=len(CLASS_FOLDERS)).to(DEVICE)
    elif MODEL_TYPE == "mlp":
        model = CableMLP(input_size=N_FEATURES * T, num_classes=len(CLASS_FOLDERS)).to(DEVICE)
    else:
        raise ValueError("MODEL_TYPE must be 'snn' or 'mlp'")

    optimizer = torch.optim.Adam(model.parameters(), lr=LR)
    criterion = nn.CrossEntropyLoss()

    train_accs, val_accs, train_losses, avg_val_steps_list = [], [], [], []

    for epoch in range(EPOCHS):
        model.train()
        train_loss = 0.0
        train_correct = 0
        train_total = 0
        epoch_spikes = {"layer0": 0.0, "layer1": 0.0, "layer2": 0.0, "layer3": 0.0}

        for x, y in train_loader:
            x = x.to(DEVICE)
            y = y.to(DEVICE)

            logits, layer_spikes, _ = model(x, return_spike_stats=True, early_exit=False)
            ce_loss = criterion(logits, y)

            total_layer_spikes = sum(layer_spikes.values())
            if MODEL_TYPE == "snn":
                spike_penalty = SPIKE_PENALTY_WEIGHT * total_layer_spikes.mean()
            else:
                spike_penalty = torch.tensor(0.0, device=DEVICE)
            loss = ce_loss + spike_penalty

            optimizer.zero_grad()
            loss.backward()
            optimizer.step()

            train_loss += ce_loss.item() * x.size(0)
            train_correct += (logits.argmax(dim=1) == y).sum().item()
            train_total += y.size(0)
            for k in epoch_spikes:
                epoch_spikes[k] += layer_spikes[k].sum().item()

        train_acc = train_correct / train_total
        train_loss = train_loss / train_total

        model.eval()
        val_correct = 0
        val_total = 0
        val_steps_used = 0
        with torch.no_grad():
            for x, y in val_loader:
                x = x.to(DEVICE)
                y = y.to(DEVICE)
                logits, _, steps_used = model(x, return_spike_stats=True,
                                              early_exit=EARLY_EXIT_CONFIDENCE is not None,
                                              confidence_threshold=EARLY_EXIT_CONFIDENCE)
                val_correct += (logits.argmax(dim=1) == y).sum().item()
                val_total += y.size(0)
                val_steps_used += steps_used * x.size(0)

        val_acc = val_correct / val_total
        avg_val_steps = val_steps_used / val_total
        train_accs.append(train_acc)
        val_accs.append(val_acc)
        train_losses.append(train_loss)
        avg_val_steps_list.append(avg_val_steps)

        n = train_total
        print(f"Epoch {epoch + 1:02d}/{EPOCHS} | ce_loss={train_loss:.4f} | "
              f"train_acc={train_acc:.4f} | val_acc={val_acc:.4f} | "
              f"L0/rec={epoch_spikes['layer0'] / n:.1f} | L1/rec={epoch_spikes['layer1'] / n:.1f} | "
              f"L2/rec={epoch_spikes['layer2'] / n:.1f} | L3/rec={epoch_spikes['layer3'] / n:.1f}")

    plot_accuracy(train_accs, val_accs, save_path=PLOTS_DIR / "accuracy_vs_epoch.png")

    # confusion matrices: validation (used during training) and test (used only now)
    def confusion(loader):
        model.eval()
        preds, labels = [], []
        with torch.no_grad():
            for x, y in loader:
                preds.append(model(x.to(DEVICE)).argmax(dim=1).cpu().numpy())
                labels.append(y.numpy())
        preds, labels = np.concatenate(preds), np.concatenate(labels)
        cm = np.zeros((len(CLASS_FOLDERS), len(CLASS_FOLDERS)), dtype=int)
        for t_, p_ in zip(labels, preds):
            cm[t_, p_] += 1
        return cm, float((preds == labels).mean())

    cm_val, val_acc_final = confusion(val_loader)
    plot_confusion(cm_val, PLOTS_DIR / "confusion_val.png",
                   f"{MODEL_TYPE.upper()} validation | acc={val_acc_final:.3f}")
    print("\nValidation confusion matrix (rows = true, cols = predicted):\n", cm_val)

    cm_test, test_acc = confusion(test_loader)
    plot_confusion(cm_test, PLOTS_DIR / "confusion_test.png",
                   f"{MODEL_TYPE.upper()} TEST | acc={test_acc:.3f}")
    print(f"\nTEST accuracy: {test_acc:.4f}")
    print("Test confusion matrix (rows = true, cols = predicted):\n", cm_test)

    save_outputs(model, optimizer, train_accs, val_accs, train_losses, avg_val_steps_list,
                 stats, test_set, test_acc, cm_test)


if __name__ == "__main__":
    if not SHOW_PLOTS:
        matplotlib.use("Agg")
    print("Device:", DEVICE)
    print("Model type:", MODEL_TYPE)
    print("Data format:", DATA_FORMAT)
    print("Input shape per recording:", [T, N_FEATURES], f"({FS:g} Hz)")
    print("Architecture:", ARCHITECTURE_NAME)
    print("Training images from:", ROOT)
    print("Saving to:", OUT_DIR)
    train()
