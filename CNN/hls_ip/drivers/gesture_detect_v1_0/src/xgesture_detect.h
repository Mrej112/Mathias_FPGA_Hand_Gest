// ==============================================================
// Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2025.1 (64-bit)
// Tool Version Limit: 2025.05
// Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
// Copyright 2022-2025 Advanced Micro Devices, Inc. All Rights Reserved.
// 
// ==============================================================
#ifndef XGESTURE_DETECT_H
#define XGESTURE_DETECT_H

#ifdef __cplusplus
extern "C" {
#endif

/***************************** Include Files *********************************/
#ifndef __linux__
#include "xil_types.h"
#include "xil_assert.h"
#include "xstatus.h"
#include "xil_io.h"
#else
#include <stdint.h>
#include <assert.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <stddef.h>
#endif
#include "xgesture_detect_hw.h"

/**************************** Type Definitions ******************************/
#ifdef __linux__
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
#else
typedef struct {
#ifdef SDT
    char *Name;
#else
    u16 DeviceId;
#endif
    u64 Cnn_ctrl_BaseAddress;
} XGesture_detect_Config;
#endif

typedef struct {
    u64 Cnn_ctrl_BaseAddress;
    u32 IsReady;
} XGesture_detect;

typedef u32 word_type;

/***************** Macros (Inline Functions) Definitions *********************/
#ifndef __linux__
#define XGesture_detect_WriteReg(BaseAddress, RegOffset, Data) \
    Xil_Out32((BaseAddress) + (RegOffset), (u32)(Data))
#define XGesture_detect_ReadReg(BaseAddress, RegOffset) \
    Xil_In32((BaseAddress) + (RegOffset))
#else
#define XGesture_detect_WriteReg(BaseAddress, RegOffset, Data) \
    *(volatile u32*)((BaseAddress) + (RegOffset)) = (u32)(Data)
#define XGesture_detect_ReadReg(BaseAddress, RegOffset) \
    *(volatile u32*)((BaseAddress) + (RegOffset))

#define Xil_AssertVoid(expr)    assert(expr)
#define Xil_AssertNonvoid(expr) assert(expr)

#define XST_SUCCESS             0
#define XST_DEVICE_NOT_FOUND    2
#define XST_OPEN_DEVICE_FAILED  3
#define XIL_COMPONENT_IS_READY  1
#endif

/************************** Function Prototypes *****************************/
#ifndef __linux__
#ifdef SDT
int XGesture_detect_Initialize(XGesture_detect *InstancePtr, UINTPTR BaseAddress);
XGesture_detect_Config* XGesture_detect_LookupConfig(UINTPTR BaseAddress);
#else
int XGesture_detect_Initialize(XGesture_detect *InstancePtr, u16 DeviceId);
XGesture_detect_Config* XGesture_detect_LookupConfig(u16 DeviceId);
#endif
int XGesture_detect_CfgInitialize(XGesture_detect *InstancePtr, XGesture_detect_Config *ConfigPtr);
#else
int XGesture_detect_Initialize(XGesture_detect *InstancePtr, const char* InstanceName);
int XGesture_detect_Release(XGesture_detect *InstancePtr);
#endif

void XGesture_detect_Start(XGesture_detect *InstancePtr);
u32 XGesture_detect_IsDone(XGesture_detect *InstancePtr);
u32 XGesture_detect_IsIdle(XGesture_detect *InstancePtr);
u32 XGesture_detect_IsReady(XGesture_detect *InstancePtr);
void XGesture_detect_EnableAutoRestart(XGesture_detect *InstancePtr);
void XGesture_detect_DisableAutoRestart(XGesture_detect *InstancePtr);

u32 XGesture_detect_Get_pred_out(XGesture_detect *InstancePtr);
u32 XGesture_detect_Get_pred_out_vld(XGesture_detect *InstancePtr);

void XGesture_detect_InterruptGlobalEnable(XGesture_detect *InstancePtr);
void XGesture_detect_InterruptGlobalDisable(XGesture_detect *InstancePtr);
void XGesture_detect_InterruptEnable(XGesture_detect *InstancePtr, u32 Mask);
void XGesture_detect_InterruptDisable(XGesture_detect *InstancePtr, u32 Mask);
void XGesture_detect_InterruptClear(XGesture_detect *InstancePtr, u32 Mask);
u32 XGesture_detect_InterruptGetEnabled(XGesture_detect *InstancePtr);
u32 XGesture_detect_InterruptGetStatus(XGesture_detect *InstancePtr);

#ifdef __cplusplus
}
#endif

#endif
