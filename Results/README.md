# Live results

`confmat_live_4` shows the confusion matrices of the live board tests (new gestures, not from the dataset), with recall (row) and precision (column) in %. `confmat_live_3` is the same without (d). Make both with `python make_confmat_figure.py`.

| Matrix | Accuracy | Source |
|---|---|---|
| CNN, PYNQ-Z2 | 70.0 % (750) | Counted from `../Dataset/live_tests/CNN_PYNQ` |
| SNN, PYNQ-Z2 | 69.2 % (250) | Counted from `../Dataset/live_tests/SNN_PYNQ` |
| SNN, XC7S6 (SPI) | 68.0 % (250) | The team's live-test matrix (`../Dataset/live_tests/SNN_XC7S6_confusion_matrix.pdf`) |
| SNN, home-made XC7S6 (I2C) | 71.2 % (250) | Counted from `../Dataset/live_tests/SNN_XC7S6_I2C` (logged with `../HomeMade_XC7S6_SNN_I2C/live_test.py`) |

Square and triangle are the hardest pair. The CNN mixes them both ways. On the home-made board, 33 of 50 squares were read as triangle, also when they were drawn smaller and faster, so it is not the 3 s window cutting off the fourth side.
