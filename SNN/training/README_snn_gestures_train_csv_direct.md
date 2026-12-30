
# snn_gestures_train_csv_direct.py
 SNN training for IMU hand gestures - Mini Project, Embedded Systems 2026 (SDU)


This is the script that trained the FINAL SNN of the Mini Project
(the model in the folder Final_SNN, test accuracy 76.9 %).
It is based on the professor's SNN lab code (snn_mlp.py) - same network class,
same training loop, same spike penalty, same fpga_weights.h export.
The image preprocessing of the lab was removed and replaced by reading IMU
recordings + z-score normalization.


-------------------------------------------------------------------------------
 1. HOW TO RUN IT
-------------------------------------------------------------------------------

 Python environment: snn_env (Python 3.12, the professor's pinned packages:
 torch, snntorch, numpy, matplotlib, scikit-learn, tqdm)

   C:\Users\zagka\Documents\snn-lab\snn_env\Scripts\activate
   python C:\Users\zagka\Desktop\Mini_project_embedded\Final_code\snn_gestures_train_csv_direct.py

 It runs on the CPU (DEVICE is "cuda" only if an NVIDIA GPU is found).
 60 epochs on the full dataset take a while (CPU) - leave it running.


-------------------------------------------------------------------------------
 2. FILE PATHS YOU MUST CHANGE ON ANOTHER PC
-------------------------------------------------------------------------------

 ROOT     (line 40)  folder with the training data
          ROOT = Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\training_data")
          -> every .csv and .npz file inside this folder is read.
          The final model used ONLY augmented_lowercase.npz (IIR-filtered dataset).
          Keep only ONE kind of file in this folder: .csv files are in g / deg/s,
          .npz files are raw int16 sensor counts - different units, do not mix them
          (the script prints a WARNING if it finds both).

 OUT_DIR  (line 97)  folder where all results are written
          OUT_DIR = Path(r"C:\Users\zagka\Desktop\Mini_project_embedded\snn_gestures_model_csv_direct")
          -> the final run was later renamed to Final_SNN.
          If the folder already exists, the results inside are OVERWRITTEN,
          so change the name (or rename the old folder) before a new run.

 Use r"..." (raw string) for Windows paths, so the backslashes are not read
 as escape characters.


-------------------------------------------------------------------------------
 3. WHAT THE NETWORK DOES (data flow)
-------------------------------------------------------------------------------

   one recording = 3 s of IMU data = 310 samples x 6 axes
        (ax, ay, az, gx, gy, gz - raw int16 counts, FIR filtered)
              |
              v
   z-score normalization per axis:   z = (x - mean[axis]) / std[axis]
        (mean and std come from the TRAIN split only)
              |
              v   (every time step t = 0 ... 309)
   fc1   6 -> 64     I1 = W1 * z[t] + b1      <- DIRECT input: the z values are
              |                                   multiplied by the weights
   LIF1  64 neurons  -> spikes 0/1               (no input LIF neurons)
              |
   fc2   64 -> 32    I2 = W2 * spk1 + b2
   LIF2  32 neurons  -> spikes 0/1
              |
   fc3   32 -> 5     I3 = W3 * spk2 + b3
   LIF3  5 neurons   (one per class)
              |
              v
   score[class] = average of the LIF3 membrane over the 310 steps
   prediction   = argmax(score)   ->  0 circle, 1 square, 2 triangle, 3 line, 4 idle

 LIF neuron (snnTorch Leaky, same rule as the HLS):
     U[t] = BETA * U[t-1] + I[t] - spike[t-1] * THRESHOLD     (delayed, subtractive reset)
     spike[t] = 1 if U[t] > THRESHOLD, else 0
 The membranes start at 0 once per recording (one button press).

 Training uses surrogate gradients (fast_sigmoid): forward pass = hard spike,
 backward pass = smooth slope, so backpropagation works through the spikes.


-------------------------------------------------------------------------------
 4. ALL SETTINGS (values of the final run, from Final_SNN\run_info.txt)
-------------------------------------------------------------------------------

 --- data ---
 CLASS_FOLDERS    ["circle","square","triangle","line","idle"]
                  class names; their ORDER gives the label numbers 0..4
                  (must be the same order in the HLS testbench and the CPU/PC code)
 CHANNELS         ["ax","ay","az","gx","gy","gz"]   order of the 6 axes
 N_FEATURES       6     values per time step that go into fc1
 T                310   time steps per recording (= samples in 3 s)
                        recordings with another length are resampled to 310
                        (linear interpolation); the .npz already has 310
 FS               103.3 Hz   = T / 3 s  (the IMU sample rate the board must use)
 CSV_POINTS       100   samples per row in the old .csv files (not used by the final run)
 NPZ_KEYS         ("X","y")   X = [N, 310, 6] data, y = [N] class names
 DROP_DUPLICATES  True  removes recordings that are exact copies
                        (the augmented dataset contains many)

 --- normalization ---
 NORMALIZATION    "zscore"   z = (x - mean) / std, per axis
                  other options: "minmax" (to 0..1), "zshift" (clip((z+3)/6, 0, 1))
 Z_RANGE          3.0   only used by "zshift"
 Final numbers (TRAIN split, raw counts):
     mean = 472.894897, 1633.956909, -4554.822754, 30.636103, -30.840189, -6.417869
     std  = 3511.437256, 3787.940430, 4445.250977, 4343.648438, 4169.450195, 4357.889648
 These are written into fpga_weights.h (norm_mean / norm_std). The FPGA must use
 EXACTLY these numbers (norm_fixed.h in the HLS is made from them).
 If you retrain, the numbers change -> norm_fixed.h must be recalculated.

 --- input layer ---
 DIRECT_INPUT     True   z values go straight into fc1 (multiplied by the weights).
                         This is the FINAL choice (the teammate's "normal first layer").
 INPUT_LIF        6      only matters when DIRECT_INPUT = False:
                         6 = one input LIF per axis, 12 = ON/OFF pair per axis
 TWO_THRESHOLDS   False  only with DIRECT_INPUT = False and INPUT_LIF = 6
 INPUT_GAIN       1.0    gain of the input LIF (not used with DIRECT_INPUT)
 LEARN_INPUT_GAIN False  (not used with DIRECT_INPUT)
 Note: with DIRECT_INPUT = True the input LIF (lif0) is still computed but its
 spikes are not used; the "input_lif" plots in plots\ are only for illustration
 and the printed name "6 input LIF" in ARCHITECTURE_NAME is just a label.

 --- neurons ---
 HIDDEN1          64     neurons in hidden layer 1 (professor's size)
 HIDDEN2          32     neurons in hidden layer 2 (professor's size)
 output           5      one LIF per class (= len(CLASS_FOLDERS))
 LIF_THRESHOLD    1.0    same threshold for every LIF (= 128 in the HLS, x128 fixed point)
 BETA             115/128 = 0.8984   leak factor. Chosen so the HLS can do it
                         exactly with integers: mem = (mem * 115) >> 7
                         (memory of a neuron ~ 1/(1-BETA) ~ 10 steps ~ 0.1 s)
 Parameters: fc1 6*64+64 = 448, fc2 64*32+32 = 2,080, fc3 32*5+5 = 165 -> 2,693 total

 --- training ---
 MODEL_TYPE       "snn"  ("mlp" = non-spiking baseline from the lab)
 BATCH_SIZE       64     recordings per training step
 EPOCHS           60     passes over the whole training set
 LR               1e-3   learning rate of the Adam optimizer
 SEED             42     fixes the random split and init -> same result every run
 VAL_FRACTION     0.15   15 % validation (checked after every epoch)
 TEST_FRACTION    0.15   15 % test (used ONCE at the end) -> 70 / 15 / 15 split,
                         stratified (every class has the same share in every split)
 SPIKE_PENALTY_WEIGHT 1e-6   loss = cross-entropy + 1e-6 * number of spikes
                         (professor's trick: fewer spikes = less work on the FPGA)
 EARLY_EXIT_CONFIDENCE None  always run all 310 steps (a gesture needs the whole window)
 SHOW_PLOTS       False  True = plots open in a window and block the script
 Loss / optimizer: CrossEntropyLoss on the averaged output membrane, Adam.


-------------------------------------------------------------------------------
 5. WHAT IS WRITTEN TO OUT_DIR
-------------------------------------------------------------------------------

 run_info.txt                      all settings of this run
 models\snn_mlp_dict.pt            trained weights (PyTorch)
 models\snn_mlp_checkpoint.pt      weights + optimizer + norm numbers + history
 models\fpga_export\fpga_weights.h C header for Vitis HLS: T_STEPS, HIDDEN1/2,
                                   NUM_CLASSES, norm_mean/std, and all weights and
                                   biases as int16 = round(w * 128)
 models\fpga_export\*_float.npy / *_int16.npy   the same weights as numpy files
 test_features\<class>\*.txt       TEST recordings as 310 rows x 6 ints
                                   = round(z * 128), already NORMALIZED.
                                   For an HLS IP that normalizes by itself, use the
                                   RAW files made by make_test_features_raw.py instead
                                   (Final_SNN\test_features_raw).
 plots\accuracy_vs_epoch.png       train / validation accuracy per epoch
 plots\confusion_val.png           validation confusion matrix
 plots\confusion_test.png          TEST confusion matrix (the number for the report)
 plots\<class>_input_lif.png       raw / normalized signal of one recording per class
 reports\history.json / .csv       accuracy and loss of every epoch
 reports\<class>_input_spikes.json example spikes (illustration only)


-------------------------------------------------------------------------------
 6. RESULT OF THE FINAL RUN (Final_SNN)
-------------------------------------------------------------------------------

 Dataset: augmented_lowercase.npz (FIR filtered), duplicates removed,
          70 / 15 / 15 -> 1,832 test recordings
 Test accuracy (Python):      76.9 %
 HLS C-simulation (Vitis):    1404 / 1832 = 76.64 %  (integer x128 version)


-------------------------------------------------------------------------------
 7. IF YOU CHANGE SOMETHING - WHAT ELSE MUST CHANGE
-------------------------------------------------------------------------------

 T, HIDDEN1, HIDDEN2, classes   -> new fpga_weights.h, rebuild the HLS IP
                                   (T_STEPS also sets the BRAM size: 310 x 6 values)
 BETA or LIF_THRESHOLD          -> BETA_NUM / LIF_THRESHOLD in the HLS .cpp
 normalization / retraining     -> new norm_mean/std -> recalculate norm_fixed.h
 sample rate of the IMU         -> must stay 103-104 Hz on the board
                                   (SAMPLE_FREQ_LIMIT = 104), otherwise the 310
                                   samples do not cover 3 s like in training
 filter (FIR vs IIR)            -> the model was trained on FIR-filtered data;
                                   the board should use the same filter
 CLASS_FOLDERS order            -> class names in the HLS testbench and CPU/PC code



# training_data - all the recordings for training
===============================================

Final_code\snn_gestures_train_csv.py reads EVERY .csv and .npz file directly in
this folder (not in subfolders - put files you do not want in a subfolder, e.g. old\).

.npz (logger.py / augmentation)  X = [N, samples, 6] raw counts, y = [N] class names
                                 each recording is resampled to 100 steps
.csv (imu_labeler.py)            one row = one recording, 100 samples, g and deg/s

Do NOT mix .csv and .npz in one run (different units) - the script warns you.
Exact duplicate recordings are removed automatically (DROP_DUPLICATES = True).
Class names must be: circle, square, triangle, line, idle (upper/lower case is ignored).
