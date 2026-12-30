# IMU Labeler: Logger and Checker (PYNQ-Z2)

Record labelled gesture windows from the PYNQ board, then check them and keep the best ones.

| File | What it does |
| :---- | :---- |
| `logger.py` | Records 3 s gesture windows and adds them to `dataset.npz`. The logger is used for the drawn training shapes.&nbsp; |
| `check_dataset.py` | Checks every window, draws them, and can keep the best N per class |
| `loggerNN.py` | Logs the network's predicted class (one number per line) next to the true label, in `numbers.np`. The logger is used for the drawn test shapes. |

---

## 1\. Setup (once)

1. Install Python 3 (Anaconda works), then in this folder:

```
pip install -r requirements.txt
```

2. Program the PYNQ-Z2 with the gesture design and run `helloworld.c` from Vitis. The board prints each window as 310 lines `idx:N  ax,ay,az,gx,gy,gz`.  
3. Find the COM port: Windows Device Manager → Ports (COM & LPT) → the USB Serial Port of the UART adapter. Close PuTTY or anything else using that port.

---

## 2\. Record: `logger.py`

```
python logger.py circle --port COM5
```

1. Press **BTN0** on the PYNQ to start a 3 s window, and draw the shape.  
2. It prints `Saved: 12 'circle' windows, 57 total` after each window. Press again for the next.  
3. **Ctrl+C** when done, then run it again with the next label.

Use exactly these labels: `circle`, `square`, `triangle`, `line`, `idle`. A typo becomes a new class. For `idle`, hold the board calmly in your hand.

Notes:

- Record a few extra per class (e.g. 55), so the checker can remove the worst.  
- Every run **adds** to `dataset.npz`. Incomplete windows are discarded automatically.  
- Inside `dataset.npz`:  
  - `X`: (N, 310, 6\) raw counts, columns ax, ay, az, gx, gy, gz;  
  - `y`: the labels.

---

## 3\. Check: `check_dataset.py`

Run it in the folder with `dataset.npz`:

```
python check_dataset.py                    # check only
python check_dataset.py --keep 50          # + dataset_50.npz with the 50 best per class
python check_dataset.py --drop 12,45,230   # + dataset_clean.npz without these window numbers
python check_dataset.py --file other.npz --show
```

For every window it rebuilds the drawn path and measures:

- **corners:** square 3–4, triangle 2–3, circle 0–2;  
- **sweep:** 360 \= full circle;  
- **roundness:** 1.00 \= perfectly round;  
- **thinness:** about 0 for a straight line;  
- **movement.**

It then gives a score (1 \= textbook) and a verdict **OK** or **CHECK** with the reason. "Looks like …" shows which class its 5 most similar windows belong to.

Output in `_check/`:

- `<class>_check.png`: a picture of every window;  
- `check_summary.csv`: all the numbers.

`--keep` and `--drop` write a **new** file (with `orig_index` \= window numbers in the original). `dataset.npz` itself is never changed. Look at the pictures before trusting the score.

---

## 4\. Test the network on the board: `loggerNN.py`

When the board runs the network and prints the predicted class as one number per line (e.g. `3`):

```
python loggerNN.py circle --port COM5
```

Do the gesture you named. Each prediction is saved with that label in `numbers.npz` (`X` \= predicted numbers, `y` \= true labels), so accuracy and a confusion matrix can be computed afterwards. Lines that aren't a whole number are printed as `Ignored: …`.

---

## Typical workflow

```
python logger.py circle   --port COM5
python logger.py square   --port COM5
python logger.py triangle --port COM5
python logger.py line     --port COM5
python logger.py idle     --port COM5
python check_dataset.py --keep 50        # look at _check/*.png
```

`dataset_50.npz` (250 windows) is then ready for training.