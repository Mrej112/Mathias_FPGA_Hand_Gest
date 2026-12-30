#ifndef _GLOBAL_DEFS_H
#define _GLOBAL_DEFS_H
/*---------------------------------------------------------
Global definitions to be used in the different source codes
----------------------------------------------------------*/
#define DIM_IN 310
#define INPUT_CH 6
#define TOTAL_IN_DIM (DIM_IN*INPUT_CH)

/*---------------------------------------------------------
Global definitions for neural network model size.  
----------------------------------------------------------*/
#define N_CONV_LAYERS 5 //Number of convolutional layers

/*---------------------------------------------------------
Convolutional layers definitions
----------------------------------------------------------*/
//Layer 1 definitions -- Pointwise
#define N_CH1_IN 6
#define N_L1_DIM (DIM_IN)
#define PAD_L1_DIM 3
//Kernels for layer 1 definitions
#define N_K_L1 12
#define N_K1_DIM 7
#define N_K1_STRIDE 1
#define N_K1_DIL 1
//Effective output definitions
#define N_DK1_DIM (N_K1_DIL*(N_K1_DIM-1)+1)
#define N_L1_OUT_DIM (N_L1_DIM+2*PAD_L1_DIM-N_K1_DIL*(N_K1_DIM-1)-1) //No stride applied

//Layer 2 definitions -- Depthwise
#define N_CH2_IN (N_K_L1)
#define N_L2_DIM (N_L1_OUT_DIM / N_K1_STRIDE + 1)
#define PAD_L2_DIM 2
//Kernels for layer 2 definitions
#define N_K_L2 (N_CH2_IN)
#define N_K2_DIM 5
#define N_K2_STRIDE 2
#define N_K2_DIL 1
//Effective output definitions
#define N_DK2_DIM (N_K2_DIL*(N_K2_DIM-1)+1)
#define N_L2_OUT_DIM (N_L2_DIM+2*PAD_L2_DIM-N_K2_DIL*(N_K2_DIM-1)-1)

//Layer 3 definitions -- Pointwise
#define N_CH3_IN (N_K_L2)
#define N_L3_DIM (N_L2_OUT_DIM / N_K2_STRIDE + 1)
#define PAD_L3_DIM 0
//Kernels for layer 1 definitions
#define N_K_L3 20
#define N_K3_DIM 1
#define N_K3_STRIDE 1
#define N_K3_DIL 1
//Effective output definitions
#define N_DK3_DIM (N_K3_DIL*(N_K3_DIM-1)+1)
#define N_L3_OUT_DIM (N_L3_DIM+2*PAD_L3_DIM-N_K3_DIL*(N_K3_DIM-1)-1)

//Layer 4 definitions -- Depthwise
#define N_CH4_IN (N_K_L3)
#define N_L4_DIM (N_L3_OUT_DIM / N_K3_STRIDE + 1)
#define PAD_L4_DIM 2
//Kernels for layer 2 definitions
#define N_K_L4 (N_CH4_IN)
#define N_K4_DIM 5
#define N_K4_STRIDE 2
#define N_K4_DIL 2
//Effective output definitions
#define N_DK4_DIM (N_K4_DIL*(N_K4_DIM-1)+1)
#define N_L4_OUT_DIM (N_L4_DIM+2*PAD_L4_DIM-N_K4_DIL*(N_K4_DIM-1)-1)

//Layer 5 definitions -- Pointwise
#define N_CH5_IN (N_K_L4)
#define N_L5_DIM (N_L4_OUT_DIM / N_K4_STRIDE + 1)
#define PAD_L5_DIM 0
//Kernels for layer 2 definitions
#define N_K_L5 26
#define N_K5_DIM 1
#define N_K5_STRIDE 1
#define N_K5_DIL 1
//Effective output definitions
#define N_DK5_DIM (N_K5_DIL*(N_K5_DIM-1)+1)
#define N_L5_OUT_DIM (N_L5_DIM+2*PAD_L5_DIM-N_K5_DIL*(N_K5_DIM-1)-1)

//Output definitions of final layer
#define OUT_DIM_LAST (N_L5_OUT_DIM/N_K5_STRIDE+1)
#define OUT_CH_LAST (N_K_L5)
#define TOTAL_SZ_TO_FC (OUT_CH_LAST*OUT_DIM_LAST)

/*---------------------------------------------------------
Fully connected layer definitions
----------------------------------------------------------*/
#define N_IN (TOTAL_SZ_TO_FC)
#define FMAP_SZ (OUT_DIM_LAST)
#define FMAP_CH (OUT_CH_LAST)
#define N_L1 5


#endif