#ifndef _DATA_TYPES_H
#define _DATA_TYPES_H

#include "ap_fixed.h"
#include "hls_stream.h"

/*---------------------------------------------------------
Data type definitions for use in the source code
----------------------------------------------------------*/
typedef ap_fixed<32, 16> data_t;
typedef hls::stream<data_t> d_stream;

#endif
