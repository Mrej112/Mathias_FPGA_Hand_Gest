/*---------------------------------------------------------
C++ file for the file conducting the operation of the convolutional layers
----------------------------------------------------------*/
#include "conv_layers.hpp"

/******************************************************
CONVOLUTIONAL LAYER 1
INPUT: ARRAY 
OUTPUT: STREAM 
POINTWISE MIXING - STRIDE - PADDING - DILATION - RELU
*******************************************************/
void hwconv_layer1(data_t in[N_CH1_IN][N_L1_DIM], d_stream& out, const data_t kernel[N_K_L1][N_CH1_IN][N_K1_DIM])
{
    #pragma HLS BIND_STORAGE variable=kernel type=rom_1p impl=lutram
    //Run through samples
    lp_cnv1_dim: for (int d = 0; d < N_L1_DIM; d+=N_K1_STRIDE)
    {
        #pragma HLS PIPELINE off
        #pragma HLS UNROLL off
        //Run through all kernels
        lp_cnv1_kf: for (int kn = 0; kn < N_K_L1; kn++)
        {
            #pragma HLS PIPELINE off
            #pragma HLS UNROLL off
            data_t sum = 0;
            //Mixing for each channel
            lp_cnv1_ch: for (int ch = 0; ch < N_CH1_IN; ch++)
            { 
                #pragma HLS PIPELINE off
                #pragma HLS UNROLL off
                lp_cnv1_kd: for (int kd = 0; kd < N_K1_DIM; kd++)
                {
                    #pragma HLS PIPELINE II = 1
                    int sample_idx = d+kd*N_K1_DIL-PAD_L1_DIM;
                    if ( !((sample_idx < 0) || (sample_idx >= N_L1_DIM)) )
                        sum += in[ch][sample_idx] * kernel[kn][ch][kd];
                }
            }
            data_t total = sum;
            if (total<0.0)
                total = 0.0;
            out.write(total);
        }
    }
} 

/******************************************************
CONVOLUTIONAL LAYER 2
INPUT: STREAM 
OUTPUT: STREAM 
DEPTHWISE NO MIXING - STRIDE - PADDING - DILATION - RELU - NO BIAS
*******************************************************/
void hwconv_layer2(d_stream& in, d_stream& out, const data_t kernel[N_K_L2][N_CH2_IN][N_K2_DIM])
{
    int writes = 0;
    int idxs = 0;
    //int reads = 0;
    data_t line_buffer[N_CH2_IN][N_DK2_DIM];
    #pragma HLS ARRAY_PARTITION variable=line_buffer type=complete dim=2

    int d = -N_DK2_DIM;
    
    lp_cnv2_dim: for (int i = 0; i < (N_L2_OUT_DIM+N_DK2_DIM-PAD_L2_DIM); i++)
    {
        #pragma HLS PIPELINE off
        //Buffer for stream values
        lp_cnv2_ch_st: for (int ch = 0; ch < N_CH2_IN; ch++)
        {
            #pragma HLS PIPELINE off
            lp_cnv2_lb_st: for (int lb = 0; lb < (N_DK2_DIM-1); lb++)
            {
                #pragma HLS UNROLL
                line_buffer[ch][lb] = line_buffer[ch][lb+1];
            }
            if (i < N_L2_DIM)
            {
                data_t new_value = in.read();
                line_buffer[ch][(N_DK2_DIM-1)] = new_value;
            }
            else
                line_buffer[ch][(N_DK2_DIM-1)] = 0;
        }
        
        //Kernel application 
        d++;
        if ((d >= -PAD_L2_DIM) && !((d+PAD_L2_DIM) % N_K2_STRIDE))
        {
            lp_cnv2_kf: for (int kn = 0; kn < N_K_L2; kn++)
            {
                #pragma HLS PIPELINE off
                data_t sum = 0;
                lp_cnv2_kd: for (int kd = 0; kd < N_K2_DIM; kd++)
                {
                    #pragma HLS PIPELINE II=2
                    int sample_idx = d+kd*N_K2_DIL;
                    if ( !((sample_idx < 0) || (sample_idx >= N_L2_DIM)) )
                    {
                        data_t prod = line_buffer[kn][kd*N_K2_DIL] * kernel[kn][0][kd];
                        sum+= prod;
                        #pragma HLS BIND_OP variable=prod op=mul impl=dsp latency=4
                    }
                }
                data_t total = sum; //Total for one kernel at one position
                if (total<0.0)
                    total = 0.0;
                out.write(total);
            }
        }
    }
}

/******************************************************
CONVOLUTIONAL LAYER 3
INPUT: STREAM 
OUTPUT: STREAM 
POINTWISE MIXING - STRIDE - PADDING - DILATION - RELU
*******************************************************/
void hwconv_layer3(d_stream& in, d_stream& out, const data_t kernel[N_K_L3][N_CH3_IN][N_K3_DIM])
{
    data_t line_buffer[N_CH3_IN][N_DK3_DIM];
    #pragma HLS ARRAY_PARTITION variable=line_buffer type=complete dim=2

    int d = -N_DK3_DIM;
    lp_cnv3_dim: for (int i = 0; i < (N_L3_OUT_DIM+N_DK3_DIM-PAD_L3_DIM); i++)
    {
        #pragma HLS PIPELINE off
        //Buffer for stream values
        lp_cnv3_ch_st: for (int ch = 0; ch < N_CH3_IN; ch++)
        {
            lp_cnv3_lb_st: for (int lb = 0; lb < (N_DK3_DIM-1); lb++)
            {
                #pragma HLS UNROLL
                line_buffer[ch][lb] = line_buffer[ch][lb+1];
            }
            if (i < N_L3_DIM)
            {   
                data_t new_value = in.read();
                line_buffer[ch][(N_DK3_DIM-1)] = new_value;
            }
            else
                line_buffer[ch][(N_DK3_DIM-1)] = 0;
        }

        d++;
        //Kernel application 
        if ( (d >= -PAD_L3_DIM) && !((d+PAD_L3_DIM) % N_K3_STRIDE) )
        {
            lp_cnv3_kf: for (int kn = 0; kn < N_K_L3; kn++)
            {
                #pragma HLS PIPELINE off
                data_t sum = 0;
                lp_cnv3_ch: for (int ch = 0; ch < N_CH3_IN; ch++)
                {
                    lp_cnv3_kd: for (int kd = 0; kd < N_K3_DIM; kd++)
                    {
                        int sample_idx = d+kd*N_K3_DIL;
                        if ( !((sample_idx < 0) || (sample_idx >= N_L3_DIM)) )
                            sum+=line_buffer[ch][kd*N_K3_DIL] * kernel[kn][ch][kd];
                    }
                }
                data_t total = sum + conv_weights::layer3_biases[kn]; //Total for one kernel at one position
                if (total<0.0)
                    total = 0.0;
                out.write(total); 
            }
        }
    }
}

/******************************************************
CONVOLUTIONAL LAYER 4
INPUT: STREAM 
OUTPUT: STREAM 
DEPTHWISE NO MIXING - STRIDE - PADDING - DILATION - RELU - NO BIAS
*******************************************************/
void hwconv_layer4(d_stream& in, d_stream& out, const data_t kernel[N_K_L4][N_CH4_IN][N_K4_DIM])
{
    data_t line_buffer[N_CH4_IN][N_DK4_DIM];
    #pragma HLS ARRAY_PARTITION variable=line_buffer type=complete dim=2

    int d = -N_DK4_DIM;
    lp_cnv4_dim: for (int i = 0; i < (N_L4_OUT_DIM+N_DK4_DIM-PAD_L4_DIM); i++)
    {
        //Buffer for stream values
        lp_cnv4_ch_st: for (int ch = 0; ch < N_CH4_IN; ch++)
        {
            lp_cnv4_lb_st: for (int lb = 0; lb < (N_DK4_DIM-1); lb++)
            {
                #pragma HLS UNROLL
                line_buffer[ch][lb] = line_buffer[ch][lb+1];
            }
            if (i < N_L4_DIM)
            {
                data_t new_value = in.read();
                line_buffer[ch][(N_DK4_DIM-1)] = new_value;
            }
            else
                line_buffer[ch][(N_DK4_DIM-1)] = 0;
        }

        d++;
        //Kernel application 
        if ( (d >= -PAD_L4_DIM) && !((d+PAD_L4_DIM) % N_K4_STRIDE) )
        {
            lp_cnv4_kf: for (int kn = 0; kn < N_K_L4; kn++)
            {
                data_t sum = 0;
                lp_cnv4_kd: for (int kd = 0; kd < N_K4_DIM; kd++)
                {
                    int sample_idx = d+kd*N_K4_DIL;
                    if ( !((sample_idx < 0) || (sample_idx >= N_L4_DIM)) )
                        sum+=line_buffer[kn][kd*N_K4_DIL] * kernel[kn][0][kd];
                }
                data_t total = sum; //Total for one kernel at one position
                if (total<0.0)
                    total = 0.0;
                out.write(total);
            }
        }
    }
}

/******************************************************
CONVOLUTIONAL LAYER 5
INPUT: STREAM 
OUTPUT: STREAM 
POINTWISE MIXING - STRIDE - PADDING - DILATION - RELU
*******************************************************/
void hwconv_layer5(d_stream& in, d_stream& out, const data_t kernel[N_K_L5][N_CH5_IN][N_K5_DIM])
{
    data_t line_buffer[N_CH5_IN][N_DK5_DIM];
    #pragma HLS ARRAY_PARTITION variable=line_buffer type=complete dim=2

    int d = -N_DK5_DIM;
    lp_cnv5_dim: for (int i = 0; i < (N_L5_OUT_DIM+N_DK5_DIM-PAD_L5_DIM); i++)
    {
        #pragma HLS PIPELINE off
        //Buffer for stream values
        lp_cnv5_ch_st: for (int ch = 0; ch < N_CH5_IN; ch++)
        {
            lp_cnv5_lb_st: for (int lb = 0; lb < (N_DK5_DIM-1); lb++)
            {
                #pragma HLS UNROLL
                line_buffer[ch][lb] = line_buffer[ch][lb+1];
            }
            if (i < N_L5_DIM)
            {
                data_t new_value = in.read();
                line_buffer[ch][(N_DK5_DIM-1)] = new_value;
            }
            else
                line_buffer[ch][(N_DK5_DIM-1)] = 0;
        }

        d++;
        //Kernel application 
        if ( (d >= -PAD_L5_DIM) && !((d+PAD_L5_DIM) % N_K5_STRIDE) )
        {
            lp_cnv5_kf: for (int kn = 0; kn < N_K_L5; kn++)
            {
                #pragma HLS PIPELINE off
                data_t sum = 0;
                lp_cnv5_ch: for (int ch = 0; ch < N_CH5_IN; ch++)
                {
                    lp_cnv5_kd: for (int kd = 0; kd < N_K5_DIM; kd++)
                    {
                        int sample_idx = d+kd*N_K5_DIL;
                        if ( !((sample_idx < 0) || (sample_idx >= N_L5_DIM)) )
                            sum+=line_buffer[ch][kd*N_K5_DIL] * kernel[kn][ch][kd];
                    }
                } 
                data_t total = sum + conv_weights::layer5_biases[kn]; //Total for one kernel at one position
                if (total<0.0)
                    total = 0.0;
                out.write(total);
            }
        }
    }
}

//Connecting convolutional layers
void conv_to_fc(data_t input[N_CH1_IN][DIM_IN], d_stream& output_flatten)
{
    #pragma HLS INLINE
    #pragma HLS DATAFLOW
    
    const auto layer1_weights = conv_weights::layer1_weights;
    const auto layer2_weights = conv_weights::layer2_weights;
    const auto layer3_weights = conv_weights::layer3_weights;
    const auto layer4_weights = conv_weights::layer4_weights;
    const auto layer5_weights = conv_weights::layer5_weights;

    d_stream temp_over_0, temp_over_1, temp_over_2, temp_over_3;
    #pragma HLS STREAM variable=temp_over_0 depth=2 
    #pragma HLS STREAM variable=temp_over_1 depth=2
    #pragma HLS STREAM variable=temp_over_2 depth=2
    #pragma HLS STREAM variable=temp_over_3 depth=2
    
    //First convolution + activation function
    hwconv_layer1(input,temp_over_0,layer1_weights);
    
    //Second convolution + activation function
    hwconv_layer2(temp_over_0,temp_over_1,layer2_weights);

    //Third convolution + activation function
    hwconv_layer3(temp_over_1,temp_over_2,layer3_weights);

    //Fourth convolution + activation function
    hwconv_layer4(temp_over_2,temp_over_3,layer4_weights);

    //Fifth convolution + activation function
    hwconv_layer5(temp_over_3,output_flatten,layer5_weights);
}
