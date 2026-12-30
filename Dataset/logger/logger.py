#!/usr/bin/env python3
"""Record IMU windows from UART, all in one .npz file.

Expects one sample per line: "idx:N  ax,ay,az,gx,gy,gz" (raw signed counts).
Usage: python3 uart_logger.py circle
"""
import argparse
import re
import time
from pathlib import Path

import numpy as np
import serial  # pip install pyserial numpy


def parse(line):
    line = re.sub(r"^\s*idx:\d+", "", line)
    parts = [p for p in re.split(r"[,;\s]+", line.strip()) if p]
    if len(parts) != 6:
        return None
    try:
        values = [int(p) for p in parts]
    except ValueError:
        return None
    return values


def save(rows, label, path):
    """Append one window to X (N, samples, 6) and y (N,)."""
    X = np.array([rows], dtype=np.int16)
    y = np.array([label])
    if path.exists():
        with np.load(path) as old:
            X = np.concatenate([old["X"], X])
            y = np.concatenate([old["y"], y])
    tmp = path.with_name(path.stem + "_tmp.npz")
    np.savez_compressed(tmp, X=X, y=y)
    tmp.replace(path)  # a crash mid-write won't corrupt the dataset
    return int((y == label).sum()), len(y)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("label", help="circle, square, triangle, line, idle ...")
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--samples", type=int, default=310, help="samples per window")
    ap.add_argument("--out", default="dataset.npz")
    args = ap.parse_args()

    path = Path(args.out)
    rows, count, last = [], 0, time.time()

    with serial.Serial(args.port, args.baud, timeout=0.2) as ser:
        ser.reset_input_buffer()
        print(f"Recording '{args.label}'. Press the board button. Ctrl+C to stop.")
        try:
            while True:
                line = ser.readline().decode("ascii", errors="ignore")
                sample = parse(line)
                if sample:
                    rows.append(sample)
                    last = time.time()
                    if len(rows) == args.samples:
                        count += 1
                        n, total = save(rows, args.label, path)
                        print(f"Saved: {n} '{args.label}' windows, {total} total")
                        rows = []
                elif rows and time.time() - last > 1.0:
                    print(f"Incomplete window ({len(rows)}/{args.samples}), discarded")
                    rows = []
        except KeyboardInterrupt:
            print(f"\nDone, {count} windows saved.")


if __name__ == "__main__":
    main()