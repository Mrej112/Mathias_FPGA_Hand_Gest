# PYNQ-Z2: CNN ↔ SNN at runtime (DFX)

The static part is the same IMU → filter → window → BRAM chain as in `../Vivado_PYNQ_CNN_SNN`. It has one reconfigurable partition with two reconfigurable modules:
- `RM1_CNN` (`gesture_detect`);
- `RM2_SNN` (`snn_mlp`).

Each module sits behind a DFX AXI shutdown manager.

| Folder | Content |
|---|---|
| `DFX_gest/` | Vivado 2025.1 project, sources only. The two `.gen/.../RM*_inst_0` block designs are kept because the `.xpr` lists them |
| `sw/helloworld.c` | PS program (Vitis). It loads the CNN module at start, then swaps when `1` (CNN) or `2` (SNN) arrives on the UART. On every window it starts the module, waits for done and prints `Prediction:<class> | Model:<0 CNN, 1 SNN>` |
| `sw/rm1.h`, `sw/rm2.h` | The partial bitstreams as C arrays (included by `helloworld.c`) |
| `exports/` | `DFX_gest_1_1.xsa` (full design, for the Vitis platform), `rm1.bin` (CNN) and `rm2.bin` (SNN) partial bitstreams |
| `figures/` | Block design screenshots |

**Build.** Use `../Tools/Vivado_2026_upgrade` → `build_dfx 1`. This needs a Vivado licence with Dynamic Function eXchange.
