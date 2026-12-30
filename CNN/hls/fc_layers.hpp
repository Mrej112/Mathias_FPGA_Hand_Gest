#ifndef _FC_LAYERS_H
#define _FC_LAYERS_H

/*---------------------------------------------------------
Header file for the file conducting the operation of the fully connected layers (fc_layers.cpp)
----------------------------------------------------------*/
#include "data_types.hpp"
#include "global_defs.hpp"

void hwfc_layer1(d_stream& in, const data_t weights[N_L1][N_IN], d_stream& out); 
void hwfc_act_layer1(d_stream& in, volatile int* prediction);
void fc_nn_inference(d_stream& input_img, volatile int* prediction);

//Weights and biases
namespace weights{

	const data_t layer1_weights[N_L1][N_IN] =
    #include "weights_cstyle/FC_L1W.txt"
	;

	const data_t layer1_biases[N_L1] =
    #include "weights_cstyle/FC_L1B.txt"
	;

}

#endif