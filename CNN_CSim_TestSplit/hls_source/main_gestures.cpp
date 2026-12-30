#include "main_gestures.hpp"

void cnn_1d(data_t imu_data[N_CH1_IN][DIM_IN], volatile int* pred_out)
{
    #pragma HLS DATAFLOW

    d_stream output_flatten;
	#pragma HLS STREAM variable=output_flatten depth=4
    
    conv_to_fc(imu_data, output_flatten);
    fc_nn_inference(output_flatten, pred_out);
}

void gesture_detect(const ap_uint<32>* input_imu_data, volatile int* pred_out)
{   
    #pragma HLS INTERFACE m_axi port=input_imu_data offset=off bundle=gesture_mem depth=TOTAL_IN_DIM
    //#pragma HLS INTERFACE s_axilite port=input_imu_data bundle=CNN_CTRL
    #pragma HLS INTERFACE s_axilite port=pred_out bundle=CNN_CTRL
    #pragma HLS INTERFACE s_axilite port=return bundle=CNN_CTRL

    
    data_t imu_data[INPUT_CH][DIM_IN];
    
    //Load data
    ap_int<16> change_type;
    for (int i = 0; i<TOTAL_IN_DIM; i++)
    {
        #pragma HLS PIPELINE II=1
        change_type = (ap_int<16>)(input_imu_data[i].range(15,0));
        imu_data[i%INPUT_CH][i/INPUT_CH] = (data_t)change_type;
    }

    cnn_1d(imu_data,pred_out);
}



    /*float norm_type[INPUT_CH][DIM_IN];
    for (int i = 0; i<TOTAL_IN_DIM; i++)
    {
        #pragma HLS PIPELINE II=1
        norm_type[i%INPUT_CH][i/INPUT_CH] = (float)(input_imu_data[i].range(15,0));
        //change_type = (ap_int<16>)(input_imu_data[i].range(15,0));
        //imu_data[i%INPUT_CH][i/INPUT_CH] = (data_t)change_type;
    }

    //Normalize data
    for (int i = 0; i<INPUT_CH; i++)
    {
        float curr_max = 0;
        float curr_min = 0;
        for (int j = 0; j<DIM_IN; j++)
        {
            float val = norm_type[i][j]; 
            if (val > curr_max)
                curr_max = val;
            if (val < curr_min)
                curr_min = val;
        }
        float range = (curr_max-curr_min != 0) ? (curr_max-curr_min) : 1;
        for (int j = 0; j<DIM_IN; j++)
        {
            float norm_val = (norm_type[i][j]-curr_min)/range;
            imu_data[i][j] = (data_t)norm_val;
        }
    }*/