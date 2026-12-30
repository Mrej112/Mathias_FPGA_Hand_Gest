/*
SHAPES DFX
 */
#include <stdint.h>
#include <stdio.h>
#include "platform.h"
#include "xil_printf.h"
#include "xsnn_mlp.h"
#include "xgpio.h"
#include "xdevcfg.h"
#include "xil_cache.h"
#include "xparameters.h"
#include "sleep.h"
#include "xgpio.h"
#include "xdfxasm.h"
#include "xuartps.h"
#include "xiltimer.h"
#include "sleep.h"
#include <string.h>

#include "rm1.h"
#include "rm2.h"

#define ALIGNMENT_CACHELINE __attribute__((aligned(64)))
#define MAX_BITSTREAM_SIZE      1913052U
#define GPIO_BASE        XPAR_AXI_GPIO_0_BASEADDR 
#define GPIO_CHANNEL     1
#define DATA_READY_MASK  0x1


//Types of neural networks
enum NN_TYPES {CNN,SNN};

//Vivado block inst.
static XGpio Gpio;
static XDcfg Dcfg;
static XDfxasm Shutdown_Manager_Inst;
static XSnn_mlp RMINST;

//DMA buffer for DFX
static unsigned char DmaBuffer[MAX_BITSTREAM_SIZE] ALIGNMENT_CACHELINE;


/************************************************
INITIALIZING UART TO SPECIFIC BAUD RATE
************************************************
void uart_set_baudrate(u32 baud)
{
    XUartPs Uart;
    XUartPs_Config* uartCfg = XUartPs_LookupConfig(XPAR_UART0_BASEADDR);
    XUartPs_CfgInitialize(&Uart, uartCfg, uartCfg->BaseAddress);
    XUartPs_SetOperMode(&Uart, XUARTPS_OPER_MODE_NORMAL);
    (void)XUartPs_SetBaudRate(&Uart, baud);
}*/

static int initGPIO(void)
{
    int status = XGpio_Initialize(&Gpio, GPIO_BASE);
    if (status != XST_SUCCESS) {
        xil_printf("ERROR: GPIO init failed\r\n");
        return XST_FAILURE;
    }
    XGpio_SetDataDirection(&Gpio, GPIO_CHANNEL, 0xFFFFFFFF); /* all inputs */
    return XST_SUCCESS;
}

/************************************************
INITIALIZE ADDRESSES FOR COMMUNICATION WITH RMs
*************************************************/
void init_RM_connection()
{
    XSnn_mlp_Config* shapeCfg;
    shapeCfg = XSnn_mlp_LookupConfig(XPAR_RM1_CNN_0_SNN_MLP_0_BASEADDR);
    int status = XSnn_mlp_CfgInitialize(&RMINST, shapeCfg);
    if (status != XST_SUCCESS)
        print("Shape detect RM Init. failed!\n");
    else
        print("Shape detect RM Init. succeeded!\n");
}

/**********************************************
INITIALIZE AXI DECOUPLING LOGIC
***********************************************/
void init_DFX_Shutdown_Manager()
{
    int status;
    XDfxasm_Config *dfxCfgPtr;
    dfxCfgPtr = XDfxasm_LookupConfig(XPAR_DFX_AXI_SHUTDOWN_MAN_0_BASEADDR);
    status = XDfxasm_CfgInitialize(&Shutdown_Manager_Inst, dfxCfgPtr, dfxCfgPtr->BaseAddress);
    if (status != XST_SUCCESS)
        print("AXI SD Manager Init. failed!\n");
    else
        print("AXI SD Manager Init. succeeded!\n");
}

/***********************************************
INITIALIZE DFX PCAP ENGINE
***********************************************/
void init_PCAP()
{
    int status;
    XDcfg_Config *dcfgCfgPtr;
    dcfgCfgPtr = XDcfg_LookupConfig(XPAR_DEVCFG_BASEADDR);
    status = XDcfg_CfgInitialize(&Dcfg,dcfgCfgPtr,dcfgCfgPtr->BaseAddr);
    if (status != XST_SUCCESS)
        print("PCAP Init. failed!\n");
    else
        print("PCAP Init. succeeded!\n");

    XDcfg_EnablePCAP(&Dcfg);
    XDcfg_SelectPcapInterface(&Dcfg);
    XDcfg_IntrClear(&Dcfg, (XDCFG_IXR_DMA_DONE_MASK | XDCFG_IXR_D_P_DONE_MASK) | XDCFG_IXR_ERROR_FLAGS_MASK);
    
    print("PCAP init complete.");
}

static int data_ready(void)
{
    return (XGpio_DiscreteRead(&Gpio, GPIO_CHANNEL) & DATA_READY_MASK) != 0;
}

/***********************************************
PROGRAM RP TO NEW RM 
***********************************************/
void DFX_LoadPartial(const unsigned char *Bitstream, unsigned int SizeBytes)
{
    int status;
    u32 IntrStatus;
    u32 SizeWords;
    uintptr_t SourceAddress;
    int DmaFinished = 0;
    int PcapFinished = 0;
    
    //Validate bitstream size.
    if ((SizeBytes == 0U) || (SizeBytes > MAX_BITSTREAM_SIZE) || ((SizeBytes % 4U) != 0U)) 
    {
        xil_printf("ERROR: Invalid bitstream size\r\n");
    }
    SizeWords = SizeBytes / 4U;

    //Copy bitstream to DMABuffer and flush
    memcpy(DmaBuffer,Bitstream,SizeBytes);
    Xil_DCacheFlushRange((INTPTR)DmaBuffer,SizeBytes);

    //Prepare PCAP controller
    while(!XDcfg_IsDmaBusy(&Dcfg));
    XDcfg_EnablePCAP(&Dcfg);
    XDcfg_SelectPcapInterface(&Dcfg);
    XDcfg_IntrClear(&Dcfg, (XDCFG_IXR_DMA_DONE_MASK | XDCFG_IXR_D_P_DONE_MASK) | XDCFG_IXR_ERROR_FLAGS_MASK);

    //Start DMA transfer
    SourceAddress = ((uintptr_t)DmaBuffer) | (uintptr_t)1U;
    status = XDcfg_Transfer(&Dcfg, (void*)SourceAddress, SizeWords, (void *)(uintptr_t)XDCFG_DMA_INVALID_ADDRESS
                            ,0U,XDCFG_NON_SECURE_PCAP_WRITE);
    if (status != XST_SUCCESS)
    {
        print("Error XDcfg_Transfer");
    }

    //While-loop until partial reconfiguration is complete
    while(1) 
    {
        IntrStatus = XDcfg_IntrGetStatus(&Dcfg);
        if ((IntrStatus & XDCFG_IXR_ERROR_FLAGS_MASK) != 0U)
        {
            print("ERROR PCAP STATUS");
        }
        if (!DmaFinished && ((IntrStatus & XDCFG_IXR_DMA_DONE_MASK) != 0U))
        {
            DmaFinished = 1;
        }
        if (!PcapFinished && ((IntrStatus & XDCFG_IXR_D_P_DONE_MASK) != 0U)) 
        {
            PcapFinished = 1;
        }
        if (DmaFinished && PcapFinished) 
        {
            break;
        }
    }
}

/***********************************************
DO DFX WITH DECOUPLING SAFETY LOGIC
***********************************************/
void DFX_SwitchRM(const unsigned char *Bitstream,unsigned int SizeBytes)
{
    //Decouple RP
    XDfxasm_SetState(&Shutdown_Manager_Inst, XDFX_ASM_SHUTDOWN_MODE);
    //Load partial bitstream
    DFX_LoadPartial(Bitstream,SizeBytes);
    //Reconnect RP
    XDfxasm_SetState(&Shutdown_Manager_Inst, XDFX_ASM_PASSTHROUGH_MODE);
}

/**********************************************
RECIEVE RM TYPE
***********************************************/
enum NN_TYPES wait_input()
{
    enum NN_TYPES nn_type;
    while (1) {
        uint8_t input = (uint8_t)(inbyte()-'0');
        if (input == 1) {
            nn_type = CNN;
            return nn_type;
        }else if (input == 2) {
            nn_type = SNN;
            return nn_type;
        }
    }
}

// returns 1 or 2 if a valid char is waiting, otherwise 0
enum NN_TYPES poll_input(void)
{
    static enum NN_TYPES tmp = CNN;
    if (!XUartPs_IsReceiveData(XPAR_UART0_BASEADDR)) return tmp;
    xil_printf("input modtaget\r\n");
    uint8_t c = XUartPs_ReadReg(XPAR_UART0_BASEADDR, XUARTPS_FIFO_OFFSET);
    xil_printf("input er: %d\r\n",c);
    if (c == '1')
    {
        tmp = CNN;
    }
    if (c == '2')
    {
        tmp = SNN;
    }
    return tmp;
}


int main()
{
    //Do initializations
    init_platform();
    xil_printf("main start\r\n");
    //uart_set_baudrate(115200);
    init_PCAP();
    init_DFX_Shutdown_Manager();
    init_RM_connection();
    if (initGPIO() != XST_SUCCESS)
    {
        cleanup_platform();
        return XST_FAILURE;
    }
    int prev = data_ready();
    
    //Initialize to CNN RM
    DFX_SwitchRM(rm1_bin, rm1_bin_len); 
    static enum NN_TYPES current_nn_type = CNN;

    usleep(10);

    print("Program started!");
    
    //Main loop
    while(1)
    {
        //enum NN_TYPES new_nn_type = wait_input();
        int cur = data_ready(); 
        /*
        //Switch RM if indicated
        if (new_nn_type != current_nn_type)
        {
            if (new_nn_type == SNN)
            {
                DFX_SwitchRM(rm2_bin, rm2_bin_len);
                current_nn_type = SNN;
            }
            else if (new_nn_type == CNN)
            {
                DFX_SwitchRM(rm1_bin, rm1_bin_len);
                current_nn_type = CNN;
            } 
        }*/

        //Switch RM if a '1' or '2' arrived on the UART
        enum NN_TYPES new_nn_type = poll_input();
        if (new_nn_type != current_nn_type)
        {
            xil_printf("ny type!!!!\r\n");
            if (new_nn_type == SNN)
            {
                xil_printf("SNN!!!!\r\n");
                DFX_SwitchRM(rm2_bin, rm2_bin_len);
                current_nn_type = SNN;
            }
            else
            {
                xil_printf("CNN!!!!\r\n");
                DFX_SwitchRM(rm1_bin, rm1_bin_len);
                current_nn_type = CNN;
            }
        }
        if (!prev && cur)            // rising edge 
        {
            usleep(1);
            XSnn_mlp_Start(&RMINST);
            while (!XSnn_mlp_IsDone(&RMINST)) {};
            u32 result = XSnn_mlp_Get_prediction(&RMINST);
            u8 tmp = current_nn_type == CNN ? 0:1;
            xil_printf("Prediction:%d  |  Model:%d\n",result,tmp);
        }
        prev = cur;
        
    }

    cleanup_platform();
    return 0;
}
