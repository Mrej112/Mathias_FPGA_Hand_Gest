#include <stdio.h>
#include <string>
#include <iostream>
#include "main_gestures.hpp"


#define SIM_SIZE 19

float idle4[TOTAL_IN_DIM] =
#include "test_gestures/idle_test3.txt"
;

float circle4[TOTAL_IN_DIM] =
#include "test_gestures/circle_test3.txt"
;

float square4[TOTAL_IN_DIM] =
#include "test_gestures/square_test3.txt"
;

float triangle4[TOTAL_IN_DIM] =
#include "test_gestures/triangle_test3.txt"
;

float line4[TOTAL_IN_DIM] =
#include "test_gestures/line_test3.txt"
;

float idle3[TOTAL_IN_DIM] =
#include "test_gestures/idle_test2.txt"
;

float circle3[TOTAL_IN_DIM] =
#include "test_gestures/circle_test2.txt"
;

float square3[TOTAL_IN_DIM] =
#include "test_gestures/square_test2.txt"
;

float triangle3[TOTAL_IN_DIM] =
#include "test_gestures/triangle_test2.txt"
;

float line3[TOTAL_IN_DIM] =
#include "test_gestures/line_test2.txt"
;

float idle2[TOTAL_IN_DIM] =
#include "test_gestures/idle_test.txt"
;

float circle2[TOTAL_IN_DIM] =
#include "test_gestures/circle_test.txt"
;

float square2[TOTAL_IN_DIM] =
#include "test_gestures/square_test.txt"
;

float triangle2[TOTAL_IN_DIM] =
#include "test_gestures/triangle_test.txt"
;

float line2[TOTAL_IN_DIM] =
#include "test_gestures/line_test.txt"
;

float idle[TOTAL_IN_DIM] = 
#include "test_gestures/idle.txt"
;

float circle[TOTAL_IN_DIM] = 
#include "test_gestures/circle.txt"
;

float square[TOTAL_IN_DIM] =
#include "test_gestures/square.txt"
;

float line[TOTAL_IN_DIM] =
#include "test_gestures/line.txt"
;

float triangle[TOTAL_IN_DIM] =
#include "test_gestures/triangle.txt"
;


void change_type(float in[TOTAL_IN_DIM], ap_uint<32> out[TOTAL_IN_DIM])
{
    for (int i = 0; i < TOTAL_IN_DIM; i++)
    {
        out[i] = (ap_uint<32>)in[i];
    }
}

int labels[SIM_SIZE] = {1,0,3,2,4,1,0,3,2,4,1,0,3,2,4,1,0,3,2};
std::string labels_str[6] = {"Circle","Idle","Line","Square","Triangle"};
float* test_imu_arr[SIM_SIZE] = {idle, circle, square, line, triangle2, idle2, circle2, square2, line3, 
                                triangle3, idle3, circle3, square3, line3, triangle4, idle4, circle4, square4, line4};

int main()
{
    setvbuf(stdout, NULL, _IONBF, 0);
    std::cout << "Start of test.\n\r" << std::endl;
    ap_uint<32> input[TOTAL_IN_DIM];
    int pred_out = -1;
    std::cout << "Extra line.\n\r" << std::endl;
    for (int i = 0; i < SIM_SIZE; i++)
    {
        change_type(test_imu_arr[i],input);
        gesture_detect(input,&pred_out);
        std::cout << "Prediction no." << i << " (" << labels_str[labels[i]] << ")" << ": " << labels_str[pred_out] << "(" << pred_out << ")";
        if (pred_out == labels[i])
            std::cout << "  |  CORRECT\n" << std::endl;
        else
            std::cout << "  |  WRONG\n" << std::endl;
    }
    std::cout << "End of test.\n\r" << std::endl;
    return 0;
}