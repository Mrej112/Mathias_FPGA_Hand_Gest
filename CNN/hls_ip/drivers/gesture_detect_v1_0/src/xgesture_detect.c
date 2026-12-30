// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2025.1 (64-bit)
// Tool Version Limit: 2025.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2025 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
/***************************** Include Files *********************************/
#include "xgesture_detect.h"

/************************** Function Implementation *************************/
#ifndef __linux__
int XGesture_detect_CfgInitialize(XGesture_detect *InstancePtr, XGesture_detect_Config *ConfigPtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(ConfigPtr != NULL);

    InstancePtr->Cnn_ctrl_BaseAddress = ConfigPtr->Cnn_ctrl_BaseAddress;
    InstancePtr->IsReady = XIL_COMPONENT_IS_READY;

    return XST_SUCCESS;
}
#endif

void XGesture_detect_Start(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL) & 0x80;
    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL, Data | 0x01);
}

u32 XGesture_detect_IsDone(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL);
    return (Data >> 1) & 0x1;
}

u32 XGesture_detect_IsIdle(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL);
    return (Data >> 2) & 0x1;
}

u32 XGesture_detect_IsReady(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL);
    // check ap_start to see if the pcore is ready for next input
    return !(Data & 0x1);
}

void XGesture_detect_EnableAutoRestart(XGesture_detect *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL, 0x80);
}

void XGesture_detect_DisableAutoRestart(XGesture_detect *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_AP_CTRL, 0);
}

u32 XGesture_detect_Get_pred_out(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_PRED_OUT_DATA);
    return Data;
}

u32 XGesture_detect_Get_pred_out_vld(XGesture_detect *InstancePtr) {
    u32 Data;

    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Data = XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_PRED_OUT_CTRL);
    return Data & 0x1;
}

void XGesture_detect_InterruptGlobalEnable(XGesture_detect *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_GIE, 1);
}

void XGesture_detect_InterruptGlobalDisable(XGesture_detect *InstancePtr) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_GIE, 0);
}

void XGesture_detect_InterruptEnable(XGesture_detect *InstancePtr, u32 Mask) {
    u32 Register;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Register =  XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_IER);
    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_IER, Register | Mask);
}

void XGesture_detect_InterruptDisable(XGesture_detect *InstancePtr, u32 Mask) {
    u32 Register;

    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    Register =  XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_IER);
    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_IER, Register & (~Mask));
}

void XGesture_detect_InterruptClear(XGesture_detect *InstancePtr, u32 Mask) {
    Xil_AssertVoid(InstancePtr != NULL);
    Xil_AssertVoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    XGesture_detect_WriteReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_ISR, Mask);
}

u32 XGesture_detect_InterruptGetEnabled(XGesture_detect *InstancePtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    return XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_IER);
}

u32 XGesture_detect_InterruptGetStatus(XGesture_detect *InstancePtr) {
    Xil_AssertNonvoid(InstancePtr != NULL);
    Xil_AssertNonvoid(InstancePtr->IsReady == XIL_COMPONENT_IS_READY);

    return XGesture_detect_ReadReg(InstancePtr->Cnn_ctrl_BaseAddress, XGESTURE_DETECT_CNN_CTRL_ADDR_ISR);
}

