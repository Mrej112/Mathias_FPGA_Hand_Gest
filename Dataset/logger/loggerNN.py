#!/usr/bin/env python3
"""Save single numbers received over UART to a .npz file.

Expects ASCII text, one number per line: 0, 1, 3 ...
Usage: python3 uart_logger.py circle
"""
import argparse
from pathlib import Path

import numpy as np
import serial  # pip install pyserial numpy


def save(value, label, path):
    """Append one number to X (N,) and its label to y (N,)."""
    X = np.array([value], dtype=np.int32)
    y = np.array([label])
    if path.exists():
        with np.load(path) as old:
            X = np.concatenate([old["X"], X])
            y = np.concatenate([old["y"], y])
    tmp = path.with_name(path.stem + "_tmp.npz")
    np.savez_compressed(tmp, X=X, y=y)
    tmp.replace(path)  # a crash mid-write won't corrupt the dataset
    return len(y)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("label", help="circle, square, triangle, line, idle ...")
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--out", default="numbers.npz")
    args = ap.parse_args()

    path = Path(args.out)
    count = 0

    with serial.Serial(args.port, args.baud, timeout=0.2) as ser:
        ser.reset_input_buffer()
        print(f"Listening for '{args.label}'. Ctrl+C to stop.")
        try:
            while True:
                line = ser.readline().decode("ascii", errors="ignore").strip()
                if not line:
                    continue
                try:
                    value = int(line)
                except ValueError:
                    print(f"Ignored: {line!r}")
                    continue
                total = save(value, args.label, path)
                count += 1
                print(f"Saved {value} ({total} total)")
        except KeyboardInterrupt:
            print(f"\nDone, {count} numbers saved.")


if __name__ == "__main__":
    main()