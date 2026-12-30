// =====================================================================
// csim_testsplit_tb.cpp - C simulation of the CNN IP (gesture_detect) on
// the whole CNN test split (1,833 windows from test_lowercase.npz).
//
// Uses the team's unchanged CNN HLS source (copied to hls_source/). Reads
// test_split.bin:  int32 N, then N x 310 x 6 int16 (time-major, as the IP
// receives it from BRAM), then N uint8 labels (0 circle, 1 idle, 2 line,
// 3 square, 4 triangle - alphabetical, same as the IP).
// Prints accuracy + confusion matrix and writes csim_predictions.csv.
// =====================================================================
#include <cstdio>
#include <cstdint>
#include <vector>
#include "hls_source/main_gestures.hpp"

// The C simulation runs in <work_dir>/hls/csim/build, four folders below
// this file, so the data file is found relative to that.
#ifndef TEST_BIN
#define TEST_BIN "../../../../test_split.bin"
#endif
#ifndef PRED_CSV
#define PRED_CSV "../../../../csim_predictions.csv"
#endif

int main()
{
    const char* names[5] = {"circle", "idle", "line", "square", "triangle"};
    FILE* f = std::fopen(TEST_BIN, "rb");
    if (!f) { std::printf("ERROR: cannot open %s\n", TEST_BIN); return 1; }
    int32_t n = 0;
    if (std::fread(&n, 4, 1, f) != 1 || n <= 0) { std::printf("ERROR: bad header\n"); return 1; }
    std::vector<int16_t> x((size_t)n * TOTAL_IN_DIM);
    std::vector<uint8_t> y(n);
    if (std::fread(x.data(), 2, x.size(), f) != x.size() || std::fread(y.data(), 1, n, f) != (size_t)n) {
        std::printf("ERROR: file too short\n"); return 1;
    }
    std::fclose(f);
    std::printf("Read %d test windows from %s\n", n, TEST_BIN);

    FILE* out = std::fopen(PRED_CSV, "w");
    if (out) std::fprintf(out, "index,label,prediction\n");

    int cm[5][6] = {{0}};                       // column 5 = prediction -1
    int correct = 0;
    ap_uint<32> input[TOTAL_IN_DIM];
    for (int w = 0; w < n; w++) {
        for (int i = 0; i < TOTAL_IN_DIM; i++)
            input[i] = (ap_uint<32>)(uint16_t)x[(size_t)w * TOTAL_IN_DIM + i];   // low 16 bits, as in BRAM
        int pred = -1;
        gesture_detect(input, &pred);
        if (pred == y[w]) correct++;
        cm[y[w]][(pred >= 0 && pred < 5) ? pred : 5]++;
        if (out) std::fprintf(out, "%d,%d,%d\n", w, y[w], pred);
        if ((w + 1) % 200 == 0) std::printf("  %d / %d done\n", w + 1, n);
    }
    if (out) std::fclose(out);

    std::printf("\nCSIM TEST SPLIT ACCURACY: %d / %d = %.2f %%\n", correct, n, 100.0 * correct / n);
    std::printf("Confusion matrix (rows = true, columns = predicted, last = none):\n");
    std::printf("%10s", "");
    for (int j = 0; j < 5; j++) std::printf("%9s", names[j]);
    std::printf("%9s\n", "none");
    for (int i = 0; i < 5; i++) {
        std::printf("%10s", names[i]);
        for (int j = 0; j < 6; j++) std::printf("%9d", cm[i][j]);
        std::printf("\n");
    }
    std::printf("Predictions written to %s\n", PRED_CSV);
    return 0;
}
