# SNN

Spiking network with leaky integrate-and-fire (LIF) neurons:
- 6 inputs (z-scored IMU values) → 64 LIF → 32 LIF → 5 LIF.
- 310 time steps, one per sample.
- β = 115/128.
- 2,693 parameters.
- Trained with snnTorch: Adam 10⁻³, 60 epochs.

The class is the output neuron whose membrane potential, summed over the 310 steps, is largest.

| Folder | Content |
|---|---|
| `training/snn_gestures_train_csv_direct.py` | Training and export (`fpga_weights.h`, normalisation values). Reads `../../Dataset/augmented_lowercase.npz` and writes to `training/output/`. In the team version both were absolute paths on the author's PC; that is the only change. The author's notes: `README_snn_gestures_train_csv_direct.md` |
| `training/make_test_features_raw.py` | Writes test windows as text for the HLS testbench. Set its three paths first |
| `hls/snn_mlp_PYNQ_BOARD.cpp` | HLS source of the IP `snn_mlp` for the PYNQ-Z2 |
| `hls/snn_mlp_pcb_optimization.cpp` | The same network for the XC7S6, "resource-reduced + FC1 feature-parallel" (its header). Both versions read raw filtered counts and normalise inside the IP |
| `hls/snn_mlp_TB_PYNQ_BOARD.cpp` | HLS testbench. It reads the folder written by `make_test_features_raw.py`; set that path on line 151 |
| `hls/fpga_weights.h`, `hls/norm_fixed.h` | Weights and the integer z-score normalisation used inside the IP. `norm_fixed.h` was called `norm_VALUES_FOR _THE_NORMALIZATION_FUNCTION.h` in the team files; renamed to the name the code includes |
| `hls_ip/pynq/` | Exported IP for the PYNQ-Z2 (used by the PYNQ and DFX projects) |
| `hls_ip/xc7s6/` | Exported IP for the XC7S6 (used by both XC7S6 projects) |
| `figures/` | HLS estimates, test confusion matrix, Vivado reports |

Both IP folders are the team's `xilinx_com_hls_snn_mlp_1_0.zip` files, unpacked. Each `component.xml` is identical to the one in the team's IP folder.
