#ifndef NORM_FIXED_H
#define NORM_FIXED_H

// ============================================================================
// z-score normalization done INSIDE the SNN IP (Mini Project)
//
// Python (training):   feature = round( (x - mean[c]) / std[c] * 128 )
// Here, integers only: feature = ( ((x << 8) - NORM_MEAN_Q[c]) * NORM_K[c] + 2^31 ) >> 32
//
//   NORM_MEAN_Q[c] = round(mean[c] * 2^8)        mean in fixed point (Q8)
//   NORM_K[c]      = round(128 / std[c] * 2^24)  "times 128, divide by std" as ONE multiply (Q24)
//   >> 32          = remove the 2^8 * 2^24 scaling again (8 + 24 = 32)
//   + 2^31         = round to the nearest integer (half of 2^32)
//
// mean / std = norm_mean / norm_std of Final_SNN/models/fpga_export/fpga_weights.h
// (TRAIN split only). If the network is retrained, these numbers must be recomputed.
// Checked on the 1832 test recordings: 3,407,376 of 3,407,520 values identical to
// Python, the other 144 differ by 1 (float rounding at exactly .5).
// ============================================================================

#define NORM_FRAC   8          // mean is stored with 8 fractional bits
#define NORM_SHIFT  32         // 8 (mean) + 24 (K)

//                                  ax       ay        az        gx     gy     gz
static const int  NORM_MEAN_Q[6] = {121061,  418293,  -1166035,  7843,  -7895, -1643};
static const int  NORM_K[6]      = {611568,  566926,   483096,   494396, 515052, 492781};

#endif
