# Dataset

All data is raw IMU counts at 104 Hz and ±4 g / ±250 dps. One window is 3 s = 310 samples × 6 axes (ax, ay, az, gx, gy, gz), recorded on the PYNQ-Z2 with `logger/logger.py`.

| File / folder | Content |
|---|---|
| `recordings_per_person/*.npz` | The recorded windows, one file per team member and helper. `X` [N, 310, 6] int16, `y` [N] label |
| `augment_dataset.ipynb` | Joins the recordings and augments them. The team file was `datasetstuff.ipynb`; it saves `augmented.npz`, which the team renamed to `augmented_lowercase.npz` after making the labels lowercase |
| `augmented_lowercase.npz` | **The training set for both networks**: 12,216 windows, labels `circle square triangle line idle`. CNN and SNN each split it 70/15/15 with seed 42 |
| `logger/` | `logger.py` records labelled windows over UART. `loggerNN.py` logs the board's predicted class next to the true label (live tests). `check_dataset.py` checks and cleans a recording. See `logger/README.md` |
| `live_tests/CNN_PYNQ/*.npz` | Live CNN test on the PYNQ-Z2: 3 × 250 new gestures. `X` = printed class number, `y` = drawn gesture |
| `live_tests/SNN_PYNQ/*.npz` | Live SNN test on the PYNQ-Z2: 250 gestures |
| `live_tests/SNN_XC7S6_confusion_matrix.pdf` | Live SNN test on the team's XC7S6 board: 250 gestures |
| `live_tests/SNN_XC7S6_I2C/*.npz` | Live SNN test on my home-made XC7S6 board: 250 gestures, logged with `HomeMade_XC7S6_SNN_I2C/live_test.py` |
| `live_tests/confmat-CNN.ipynb` | Team notebook for the CNN matrix |

The two networks number their classes differently. The CNN uses alphabetical order (`circle idle line square triangle`). The SNN uses `circle square triangle line idle`. `../Results/make_confmat_figure.py` handles both.

`augmented_lowercase.npz` is 41 MB and already compressed. That is above GitHub's 25 MB limit for uploads through the browser, but below the 100 MB limit for git and GitHub Desktop.
