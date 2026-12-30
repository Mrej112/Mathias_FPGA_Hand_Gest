#ifndef _CONV_LAYERS_H
#define _CONV_LAYERS_H

/*---------------------------------------------------------
Header file for the file containing the code for the convolutional layers (conv_layers.cpp)
----------------------------------------------------------*/

#include "data_types.hpp"
#include "global_defs.hpp"

void hwconv_layer1(data_t in[N_CH1_IN][N_L1_DIM], d_stream& out, const data_t kernel[N_K_L1][N_CH1_IN][N_K1_DIM]);
void hwconv_layer2(d_stream& in, d_stream& out, const data_t kernel[N_K_L2][N_CH2_IN][N_K2_DIM]);
void hwconv_layer3(d_stream& in, d_stream& out, const data_t kernel[N_K_L3][N_CH3_IN][N_K3_DIM]);
void hwconv_layer4(d_stream& in, d_stream& out, const data_t kernel[N_K_L4][N_CH4_IN][N_K4_DIM]);
void hwconv_layer5(d_stream& in, d_stream& out, const data_t kernel[N_K_L5][N_CH5_IN][N_K5_DIM]);

void conv_to_fc(data_t input[N_CH1_IN][DIM_IN], d_stream& output_flatten);

//Weights and biases
namespace conv_weights
{
    const data_t layer1_weights[N_K_L1][N_CH1_IN][N_K1_DIM] =
    #include "weights_cstyle/CNN_L1W.txt"
    ;

    //const data_t layer1_biases[N_K_L1] =
    //#include "weights_cstyle/CNN_L1B.txt"
    //;

    const data_t layer2_weights[N_K_L2][N_CH2_IN][N_K2_DIM] = 
    #include "weights_cstyle/CNN_DW1W.txt"
    ;

    const data_t layer3_weights[N_K_L3][N_CH3_IN][N_K3_DIM] = 
    #include "weights_cstyle/CNN_L2W.txt"
    ;

    const data_t layer3_biases[N_K_L3] = 
    #include "weights_cstyle/CNN_L2B.txt"
    ;
    
    const data_t layer4_weights[N_K_L4][N_CH4_IN][N_K4_DIM] = 
    #include "weights_cstyle/CNN_DW2W.txt"
    ;

    const data_t layer5_weights[N_K_L5][N_CH5_IN][N_K5_DIM] = 
    #include "weights_cstyle/CNN_L3W.txt"
    ;

    const data_t layer5_biases[N_K_L5] = 
    #include "weights_cstyle/CNN_L3B.txt"
    ;
}

#endif