

// ============================================================================
// SNN Inference for Vitis HLS - Mini Project (IMU gestures)
// Resource-reduced + FC1 feature-parallel version
// i changed this: the IP now reads RAW filtered IMU counts from the BRAM and does the
//                  z-score normalization itself (read_and_normalize, see norm_fixed.h)
// ============================================================================

#include "ap_int.h"
#include "fpga_weights.h"
#include "norm_fixed.h"   // i changed this: mean/std of the training as integers

typedef ap_int<16> data_t;
typedef ap_int<16> weight_t;
typedef ap_int<32> acc_t;
typedef ap_uint<1> spike_t;

#define N_WORDS (T_STEPS * N_FEATURES / 2)   // i changed this: 930 words, 2 samples per 32-bit word

// ---------------------------------------------------------------------------
// LIF parameters
// ---------------------------------------------------------------------------
static const acc_t BETA_NUM = 115;
static const acc_t LIF_THRESHOLD = WEIGHT_SCALE;

// ---------------------------------------------------------------------------
// Unroll factors
// ---------------------------------------------------------------------------
static const int FC1_NEURON_UNROLL = 4;
static const int FC2_NEURON_UNROLL = 4;
static const int FC3_OUT_UNROLL    = 5; //i changed this 4 to 5

// ============================================================================
// LIF update
// ============================================================================
static spike_t lif_update(acc_t input_current, acc_t &mem)
{
#pragma HLS INLINE

    // Determine reset from the previous membrane voltage.
    spike_t previous_spike = (mem > LIF_THRESHOLD);

    // Integrate current and apply the delayed reset.
    mem = ((mem * BETA_NUM) >> 7) + input_current;

    if (previous_spike) {
        mem -= LIF_THRESHOLD;
    }

    // Generate the current spike without immediately resetting mem.
    return (mem > LIF_THRESHOLD) ? spike_t(1) : spike_t(0);
}

// ============================================================================
// Read input features from BRAM
// ============================================================================
// i changed this: was read_features_from_bram() (only copied the values).
// Now it also normalizes them: round((x - mean) / std * 128), with integers only.
static void read_and_normalize(
    const ap_uint<32> *feature_mem,
    data_t features[T_STEPS][N_FEATURES]
) {
#pragma HLS INLINE off

    // feature_mem holds RAW IMU counts: t = 0 (ax..gz), t = 1 (ax..gz), ...
    // Each value becomes round((x - mean) / std * 128), the same as in Python.
    
    for (int i = 0; i < T_STEPS * N_FEATURES; i++) {
#pragma HLS PIPELINE II=1

        int t = i / N_FEATURES;
        int f = i % N_FEATURES;          // which axis: 0 = ax ... 5 = gz

        // i changed this: the 4 lines below are the normalization (was: features[t][f] = feature_mem[i];)
        ap_uint<32> word = feature_mem[i >> 1]; // i changed this: word i/2 (was feature_mem[i])
        ap_int<16>  s16  = (i & 1) ? (ap_int<16>)word.range(31,16)    // i changed this: odd i  -> upper half
                                   : (ap_int<16>)word.range(15,0);    //                 even i -> lower half
        ap_int<32> raw  = s16;
        ap_int<32> num  = (raw << NORM_FRAC) - NORM_MEAN_Q[f];        // (x - mean) in Q8
        ap_int<48> prod = (ap_int<48>)num * NORM_K[f];                // * 128 / std
        ap_int<48> z128 = (prod + ((ap_int<48>)1 << (NORM_SHIFT - 1))) >> NORM_SHIFT;  // round

        features[t][f] = (data_t)z128;
    }
}

// ============================================================================
// FC1 + LIF
// ============================================================================
static void fc1_lif(
    data_t x[N_FEATURES],
    spike_t spk1[HIDDEN1],
    acc_t mem1[HIDDEN1]
) {
#pragma HLS INLINE off

//#pragma HLS ARRAY_PARTITION variable=fc1_w cyclic factor=FC1_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=fc1_w cyclic factor=2 dim=2
//#pragma HLS ARRAY_PARTITION variable=fc1_b cyclic factor=FC1_NEURON_UNROLL dim=1

//#pragma HLS ARRAY_PARTITION variable=x cyclic factor=2 dim=1
//#pragma HLS ARRAY_PARTITION variable=mem1 cyclic factor=FC1_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=spk1 cyclic factor=FC1_NEURON_UNROLL dim=1

    for (int h = 0; h < HIDDEN1; h++) {
        #pragma HLS PIPELINE off
//#pragma HLS UNROLL factor=FC1_NEURON_UNROLL

        acc_t sum = 0; // i changed this from acc_t acc = fc1_b[h]; to acc_t sum = 0;

        for (int i = 0; i < N_FEATURES; i += 2) {
#pragma HLS PIPELINE off

            if (x[i] != 0) {
                sum += ((acc_t)x[i] * (acc_t)fc1_w[h][i]); // i removed the >> 7
            }

            if (x[i + 1] != 0) {
                sum += ((acc_t)x[i + 1] * (acc_t)fc1_w[h][i + 1]); // i removed the >> 7
            }
        }
        acc_t acc = fc1_b[h] + (sum >> 7); //i changed this

        spk1[h] = lif_update(acc, mem1[h]);
    }
}

// ============================================================================
// FC2 + LIF
// ============================================================================
static void fc2_lif(
    spike_t spk1[HIDDEN1],
    spike_t spk2[HIDDEN2],
    acc_t mem2[HIDDEN2]
) {
#pragma HLS INLINE off
#pragma HLS BIND_STORAGE variable=fc2_w type=rom_1p impl=lutram


//#pragma HLS ARRAY_PARTITION variable=fc2_w cyclic factor=FC2_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=fc2_b cyclic factor=FC2_NEURON_UNROLL dim=1

//#pragma HLS ARRAY_PARTITION variable=mem2 cyclic factor=FC2_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=spk2 cyclic factor=FC2_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=spk1 cyclic factor=FC1_NEURON_UNROLL dim=1

    for (int h = 0; h < HIDDEN2; h++) {
        #pragma HLS PIPELINE off
//#pragma HLS UNROLL factor=FC2_NEURON_UNROLL

        acc_t acc = fc2_b[h];

        for (int i = 0; i < HIDDEN1; i++) {
#pragma HLS PIPELINE off

            if (spk1[i]) {
                acc += fc2_w[h][i];
            }
        }

        spk2[h] = lif_update(acc, mem2[h]);
    }
}

// ============================================================================
// FC3 output layer
// ============================================================================
static void fc3_lif(
    spike_t spk2[HIDDEN2],
    spike_t spk3[NUM_CLASSES],
    acc_t mem3[NUM_CLASSES]
) {
//#pragma HLS INLINE off

//#pragma HLS ARRAY_PARTITION variable=fc3_w complete dim=1
//#pragma HLS ARRAY_PARTITION variable=fc3_b complete dim=1
//#pragma HLS ARRAY_PARTITION variable=spk3 complete dim=1
//#pragma HLS ARRAY_PARTITION variable=mem3 complete dim=1

    for (int o = 0; o < NUM_CLASSES; o++) {
        #pragma HLS PIPELINE off
//#pragma HLS UNROLL factor=FC3_OUT_UNROLL

        acc_t acc = fc3_b[o];

        for (int i = 0; i < HIDDEN2; i++) {
#pragma HLS PIPELINE off
            if (spk2[i]) {
                acc += fc3_w[o][i];
            }
        }

        spk3[o] = lif_update(acc, mem3[o]);
    }
}

// ============================================================================
// Argmax
// ============================================================================
static int argmax_logits(acc_t logits_sum[NUM_CLASSES])
{
#pragma HLS INLINE

    int best = 0;
    acc_t best_val = logits_sum[0];

    for (int i = 1; i < NUM_CLASSES; i++) {
#pragma HLS UNROLL

        if (logits_sum[i] > best_val) {
            best_val = logits_sum[i];
            best = i;
        }
    }

    return best;
}

// ============================================================================
// SNN core
// ============================================================================
static int snn_core(
    data_t features[T_STEPS][N_FEATURES],
    acc_t logits_out[NUM_CLASSES]
)
{
#pragma HLS INLINE off

    acc_t mem1[HIDDEN1];
    acc_t mem2[HIDDEN2];
    acc_t mem3[NUM_CLASSES];

    spike_t spk1[HIDDEN1];
    spike_t spk2[HIDDEN2];
    spike_t spk3[NUM_CLASSES];

    acc_t logits_sum[NUM_CLASSES];

//#pragma HLS ARRAY_PARTITION variable=mem1 cyclic factor=FC1_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=mem2 cyclic factor=FC2_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=mem3 complete dim=1

//#pragma HLS ARRAY_PARTITION variable=spk1 cyclic factor=FC1_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=spk2 cyclic factor=FC2_NEURON_UNROLL dim=1
//#pragma HLS ARRAY_PARTITION variable=spk3 complete dim=1

//#pragma HLS ARRAY_PARTITION variable=logits_sum complete dim=1

    for (int i = 0; i < HIDDEN1; i++) {
#pragma HLS PIPELINE II=1
        mem1[i] = 0;
        spk1[i] = 0;
    }

    for (int i = 0; i < HIDDEN2; i++) {
#pragma HLS PIPELINE II=1
        mem2[i] = 0;
        spk2[i] = 0;
    }

    for (int i = 0; i < NUM_CLASSES; i++) {
#pragma HLS UNROLL
        mem3[i] = 0;
        spk3[i] = 0;
        logits_sum[i] = 0;
    }

    for (int t = 0; t < T_STEPS; t++) {
        fc1_lif(features[t], spk1, mem1);
        fc2_lif(spk1, spk2, mem2);
        fc3_lif(spk2, spk3, mem3);

        for (int o = 0; o < NUM_CLASSES; o++) {
#pragma HLS UNROLL
            logits_sum[o] += mem3[o];
        }
    }

    for (int o = 0; o < NUM_CLASSES; o++) {
    #pragma HLS UNROLL
        logits_out[o] = logits_sum[o];
    }

    return argmax_logits(logits_sum);
}


// ============================================================================
// Top-level HLS function
// i changed this: PS writes RAW IMU counts into BRAM (1860 int16), not normalized values.
// HLS normalizes them, runs the SNN and returns prediction + logits through AXI-Lite.
// ============================================================================
void snn_mlp(
    const ap_uint<32> *feature_mem,
    volatile ap_uint<32> *prediction
    //volatile acc_t logits_out[NUM_CLASSES]
) {
#pragma HLS INTERFACE m_axi port=feature_mem offset=off bundle=gmem depth=930
//#pragma HLS INTERFACE s_axilite port=feature_mem bundle=CTRL
#pragma HLS INTERFACE ap_vld port=prediction
//#pragma HLS INTERFACE s_axilite port=logits_out bundle=CTRL
#pragma HLS INTERFACE ap_ctrl_hs port=return

    data_t features[T_STEPS][N_FEATURES];

#pragma HLS BIND_STORAGE variable=features type=ram_2p impl=lutram

//#pragma HLS ARRAY_PARTITION variable=features complete dim=2

    read_and_normalize(feature_mem, features);   // i changed this: was read_features_from_bram()

    acc_t local_logits[NUM_CLASSES];
    //#pragma HLS ARRAY_PARTITION variable=local_logits complete dim=1

    int pred = snn_core(features, local_logits);

    *prediction = (ap_uint<32>)pred;

    //for (int i = 0; i < NUM_CLASSES; i++) {
    //#pragma HLS UNROLL
    //    logits_out[i] = local_logits[i];
    //}
}