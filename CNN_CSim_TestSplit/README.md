# CNN C-simulation on the full test split

Checks the CNN IP (`gesture_detect`; `hls_source/` is a copy of `../CNN/hls`, the same files)
against its software model on the CNN's 1,833 test windows. The windows are in
`test_split.bin`: raw 16-bit counts, the same split as the training notebook.

* **Vitis C-sim** (`run_csim.bat`, Vitis 2026.1, about 12 min): **72.45 %** (1,328/1,833).
  See `results/csim_log_summary.txt` and `results/csim_predictions.csv`.
* **Software reference** (`reference/cnn_reference.py`, numpy only):
  - the same weights in floating point: 72.45 %;
  - an exact copy of the HLS number format `ap_fixed<32,16>`: 72.45 %.
* **Agreement:** the C-sim matches the floating-point model on 1,830/1,833 windows (99.8 %)
  and the fixed-point copy on all 1,833.
* The IP takes raw counts (no normalisation) and computes in `ap_fixed<32,16>`.

`test_split.bin` holds the CNN's test split (`test_lowercase.npz`, written by `../CNN/training/cnn_training.ipynb`). Format: int32 N, then N × 310 × 6 int16 (time-major, as in the BRAM),
then N uint8 labels (0 circle, 1 idle, 2 line, 3 square, 4 triangle).
