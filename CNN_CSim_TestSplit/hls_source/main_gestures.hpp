
#include "data_types.hpp"
#include "global_defs.hpp"
#include "conv_layers.hpp"
#include "fc_layers.hpp"

void cnn_1d(data_t imu_data[N_CH1_IN][DIM_IN], volatile int* pred_out);
void gesture_detect(const ap_uint<32>* input_imu_data, volatile int* pred_out);