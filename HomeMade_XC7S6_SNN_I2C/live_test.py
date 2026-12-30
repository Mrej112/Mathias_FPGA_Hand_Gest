#!/usr/bin/env python3
"""Live test of the home-made XC7S6 board.

The board sends the SNN's class as ONE RAW BYTE (0-4, not ASCII text)
at 9600 baud, 8N1, after every 3 s window:
    0 circle  1 square  2 triangle  3 line  4 idle

Usage (pip install pyserial numpy):
    python live_test.py COM5                 # just print the predictions
    python live_test.py COM5 --label circle  # also save them, drawn gesture = circle

Each saved result goes to live_test_xc7s6_i2c.npz: X = class number,
y = the gesture you drew (the same format as ../Dataset/live_tests).
Press BUTTON_1 on the board, draw the gesture within 3 s, wait for the line
(LED_1 is off while recording; LED_3 blinks off while the SNN runs).
Ctrl+C to stop.
"""
import argparse
from pathlib import Path

import numpy as np
import serial

NAMES = ["circle", "square", "triangle", "line", "idle"]


def save(value, label, path):
    X = np.array([value], dtype=np.int32)
    y = np.array([label])
    if path.exists():
        with np.load(path) as old:
            X = np.concatenate([old["X"], X])
            y = np.concatenate([old["y"], y])
    tmp = path.with_name(path.stem + "_tmp.npz")
    np.savez_compressed(tmp, X=X, y=y)
    tmp.replace(path)
    return X, y


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("port", help="the board's COM port, e.g. COM5 (Device Manager -> Ports)")
    ap.add_argument("--label", choices=NAMES, help="gesture you are drawing; saves the results")
    ap.add_argument("--baud", type=int, default=9600)
    ap.add_argument("--out", default="live_test_xc7s6_i2c.npz")
    args = ap.parse_args()
    path = Path(args.out)

    with serial.Serial(args.port, args.baud, timeout=0.5) as ser:
        ser.reset_input_buffer()
        print(f"Listening on {args.port} at {args.baud} baud. Press BUTTON_1 and draw. Ctrl+C to stop.")
        try:
            while True:
                b = ser.read(1)
                if not b:
                    continue
                v = b[0]
                name = NAMES[v] if v < len(NAMES) else f"unknown byte {v}"
                if args.label and v < len(NAMES):
                    X, y = save(v, args.label, path)
                    mine = X[y == args.label]
                    right = int(np.sum(mine == NAMES.index(args.label)))
                    print(f"-> {name:9s}  ({right}/{len(mine)} correct for {args.label})")
                else:
                    print(f"-> {name}")
        except KeyboardInterrupt:
            print("\nStopped.")


if __name__ == "__main__":
    main()
