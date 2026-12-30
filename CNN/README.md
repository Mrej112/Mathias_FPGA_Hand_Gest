# CNN

1-D CNN on the raw 310 × 6 window (no normalisation).

```
Conv1d 6→12 (k7, pad 3) → ReLU → depthwise k5 stride 2 + pointwise 12→20 → ReLU
→ depthwise k5 stride 2 dilation 2 + pointwise 20→26 → ReLU → dense 1976→5
```

11,355 parameters, 87 % of them in the dense layer. Trained with Adam, lr 10⁻³, 50 epochs, batch 64.

| Folder | Content |
|---|---|
| `training/cnn_training.ipynb` | Training and export of the weights (team file `esfinalarchtest.ipynb`). Reads `../../Dataset/augmented_lowercase.npz` and splits it 70/15/15 (seed 42, stratified) into `train_/val_/test_lowercase.npz`. Test accuracy: 72.45 % |
| `hls/` | Vitis HLS source of the IP `gesture_detect`. Data type is `ap_fixed<32,16>`. AXI-Lite for start/done/prediction, m_axi to read the window from BRAM |
| `hls/weights_cstyle/` | The trained weights as C arrays (included by `conv_layers.hpp`) |
| `hls/test_gestures/` | 25 recorded windows for the team's testbench `gestures_tb.cpp` |
| `hls/reports/` | HLS synthesis report and C-sim summary |
| `hls_ip/` | The exported IP (`gesture_detect.zip` unpacked). The PYNQ and DFX projects use it as their IP repository |
| `figures/` | Vivado block design and report screenshots, live-test matrix |

To make the IP again in Vitis 2026.1: create an HLS component with the files in `hls/` (`hls_config.cfg`), then run C synthesis and Package.

The whole 1,833-window test split through the HLS code is in `../CNN_CSim_TestSplit`. It gives 72.45 %, the same as the trained model.
