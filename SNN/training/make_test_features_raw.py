#!/usr/bin/env python3
"""
Mini Project - raw test files for the HLS C-sim of the SNN with normalization inside.

For every file in Final_SNN/test_features/<class>/<name>.txt (normalized, round(z*128))
this writes Final_SNN/test_features_raw/<class>/<name>.txt with the RAW IMU counts of
the same recording (310 rows x 6 ints: ax ay az gx gy gz), taken from the .npz.

The name tells which recording it is:  augmented_lowercase_00001.txt -> X[1] of
augmented_lowercase.npz  (the training script names .npz recordings <file stem>_<index>).
"""
from pathlib import Path
import numpy as np

NPZ = Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\training_data\augmented_lowercase.npz")
SRC = Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\Final_SNN\test_features")
DST = Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\Final_SNN\test_features_raw")

with np.load(NPZ, allow_pickle=False) as d:
    X = d["X"]

n = 0
for txt in sorted(SRC.glob("*/*.txt")):
    stem = txt.stem                                   # e.g. augmented_lowercase_00001
    if not stem.startswith(NPZ.stem + "_"):
        raise RuntimeError(f"{txt.name} is not from {NPZ.name}")
    idx = int(stem.rsplit("_", 1)[1])
    raw = X[idx].astype(np.int32)                     # [310, 6] raw counts
    out = DST / txt.parent.name / txt.name
    out.parent.mkdir(parents=True, exist_ok=True)
    np.savetxt(out, raw, fmt="%d")
    n += 1

print(f"Wrote {n} raw test files to {DST}")
