/*---------------------------------------------------------
C++ file for the file conducting the operation of the fully connected layers
----------------------------------------------------------*/
#include "fc_layers.hpp"

//Fully connected layer
void hwfc_layer1(d_stream& in, const data_t weights[N_L1][N_IN], d_stream& out) 
{
	data_t sum_arr[N_L1] = {0.0};
	#pragma HLS ARRAY_PARTITION variable=sum_arr type=complete
	#pragma HLS ARRAY_PARTITION variable=weights type=cyclic factor=N_L1
	
	lp_fc1_1: for (int i = 0; i < N_IN; ++i)  //Run through input stream for total number N_IN of inputs
	{
		data_t input = in.read(); //Read input
		lp_fc1_2: for (int j = 0; j < N_L1; ++j) //Add output to all output neutrons
		{
			#pragma HLS UNROLL factor = N_L1
			sum_arr[j] += input * weights[j][i/FMAP_CH+(i%FMAP_CH)*FMAP_SZ];
		}
    }
	lp_fc1_3: for (int k = 0; k < N_L1; ++k) //Add bias to the outputs and write them to a stream
	{
		#pragma HLS UNROLL factor = N_L1
		out.write(sum_arr[k]+weights::layer1_biases[k]);
	}
}

//Find max value
void hwfc_act_layer1(d_stream& in, volatile int* prediction)
{
	int max_idx = -1;
	data_t max_val = -126;
	lp_actf_3: for (int i = 0; i < N_L1; i++){
		data_t input = in.read();
		if (input > max_val){
			max_idx = (int)i;
			max_val = input;
		}
	}
	*prediction = max_idx;
}

//Connecting the fully connected layers
void fc_nn_inference(d_stream& input_img, volatile int* prediction)
{
	#pragma HLS INLINE
	#pragma HLS DATAFLOW

	d_stream temp_output;
	#pragma HLS STREAM variable=temp_output depth=2

	const auto layer1_weights = weights::layer1_weights;

	hwfc_layer1(input_img, layer1_weights, temp_output);
	hwfc_act_layer1(temp_output, prediction);
}