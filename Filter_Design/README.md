# Mini-Project Filters

IMU data size: 310  

## Different IMU used

Remember that the IMU on both the PYNQ board and PCB board are different and they both have their own integrated filter!!! Both PYNQ and PCB IMU use their own lowpass filter by default without any way to fully disable it so that has to be taken into consideration for the created filters.  

### PCB IMU board Filter:
LPF2_XL_EN and LPF1_BW_SEL are both set to 0. HPCF isn’t used Bandwidth is ODR/2. Image to the right shows the ODR filter. We are using ODR 0100 as the sampling rate is 104 Hz so bandwidth is 104 Hz/2=52 Hz.  

| ![Brian IMU register and filter tables](IMU_datasheet_Images/IMU_brianboard_bandwidth_selection.jpg) | ![Brian IMU register and filter tables](IMU_datasheet_Images/IMU_brianboard_ODR_settings.jpg) |
| --- | --- |

As LPF2_XL_EN and LPF1_BW_SEL are set to 0, the FS_XL is also set to 00 as default. Accelerometer is at ±2 g.

> **Used setting:** ±2 g is only this chip's power-up default. It was changed to **±4 g** to match the PYNQ IMU and the training data: CTRL1_XL = 0x48 on this LSM6DS3. On the home-made board `i2c_ctrl.vhd` reads WHO_AM_I and writes the right value by itself (see `HomeMade_XC7S6_SNN_I2C`).

![PYNQ IMU register and filter tables](IMU_datasheet_Images/IMU_brianboard_accelerometer_fullscale_selection.jpg)

### PYNQ board  
HP_SLOPE_XL_EN and LPF2_XL_EN are both set to 0. HPCF_XL isn’t used. Bandwidth is ODR/2. Image to the right shows the ODR filter. We are using ODR 0100 as the sampling rate is 104 Hz so bandwidth is 104 Hz/2=52 Hz.

| ![Brian IMU register and filter tables](IMU_datasheet_Images/IMU_PYNQ_bandwidth_selection.jpg) | ![Brian IMU register and filter tables](IMU_datasheet_Images/IMU_PYNQ_ODR_settings.jpg) |
| --- | --- |

As HP_SLOPE_XL_EN and LPF2_XL_EN are set to 0, the FS_XL is also set to 00 as default. Accelerometer is at ±4 g, which is NOT the same default scale as the Brian board.  

> **Used setting:** ±4 g, CTRL1_XL = 0x40 (104 Hz) on this LSM6DSO32. Both boards therefore give the same counts per g.

![PYNQ IMU register and filter tables](IMU_datasheet_Images/IMU_PYNQ_accelerometer_fullscale_selection.jpg)

## Filter design choices

### Passband & Stopband:
When designing our filters, we want to filter out noise but be sure to keep the gesture information / energy from our hand movement. A small test has been made where raw data was recorded for one of each 5 gestures. The measurements are 310 samples at a sampling frequency of 104 hz over ~3 seconds. The mean has been subtracted, removing the constant part, mainly the gravity so only the movement is left. A Hann window has been applied, and the FFT has been taken. The window fades both ends smoothly to zero to prevent spectral leakage from edge discontinuity. The power spectrum |X(f)|² then shows frequency bins displayed below from 0 to 14 Hz. The energy share below different benchmarks has been summed, and 6 Hz seems to be a good point for the passband edge, as ~90% of usable gesture energy is retained across different shapes. The stop band is placed at 12 Hz, as only a few percent energy is left above this point. These few percent will include the fast movement spikes from taps, slaps of the cable against the table and tremors - these spikes look dramatic but carry little energy. Idle is not a gesture, and mostly just noise & small hand tremors - as there is no real movement, the spectral energy is quite spread out.  

![Gesture frequency and cumulative energy plots](Filter_Matlab_Content/Raw_spectra_smaller.png)
![Gesture frequency and cumulative energy plots](Filter_Matlab_Content/Handdrawnfigures_mean_spectral_energy.png)

### Sampling frequency:

In the filter lab in Embedded Systems lecture 5, the Data Generator IP reads the IMU at 33800 Hz. This is above the output data rate for the IMU and multiple readouts are clones because of oversampling. The amount of FIR taps and computation per second also grows with the square of the sampling rate, meaning a lot of work. As we are working with slow hand movements and have to use our homemade FPGA board with low resources - a slow sampling frequency can be used to great benefit. The IMU can only produce samples at fixed steps: 26, 52, 104, 208, 416 … Hz. 104 Hz has been chosen, with the option to decimate down a bit if we have size and computation problems later with the networks. With this sampling frequency (Nyquist) we can represent movements with up to 52 Hz. This covers the hand movements and leaves plenty of headroom to display janks, tremors and bonks of the boards.  

## Why IIR filter is used over FIR
This section compares the IIR filter with the FIR filter to explain why the IIR filter was chosen  
### Filter Delay
Filters receive 310 samples with a sampling frequency of 104 Hz so getting the 310 samples takes 310/104 = 2.98 s (Time window for one drawn shape).  

### FIR  
FIR filters the samples by taking the current sample amount and the previous 31 samples (Order 31) before it to output the same sample with the noisy spikes averaged out. FIR filters have a longer delay as a result. When filtering the first 31 samples, there will be transient spikes as there’s not enough real sample data for the filter to properly average out the noisy spikes.  

FIR filter has a delay of 15.5 samples (149 ms) as the filter has a length of 32 tabs (31 order) and the first half of tabs is a mirror image of the second half of tabs (31/2=15.5), so peak of the filter is located at 15.5 samples. 

𝑡 = 𝜏/𝑓𝑠 = 15.5/104 𝐻𝑧 = 0.149 𝑠 = 149 𝑚𝑠  

### IIR  
The IIR filter has a delay that depends on the frequency. Since the filter's phase response is non-linear, there isn’t a simple equation for obtaining the delay. Instead the timing delay is found by comparing the two polar pairs, in each section, based on their polar coordinates.  

The gesture energy lies mostly in the 1-2 Hz range (As seen in the “Passband and stopband section).

The delay for filter at 2 Hz is calculated for comparing with FIR filter:  

In the coefficient file for IIR filter, all coefficients are written. They’re used for the IIR biquad equation, which is shown in section “Filter Calculation cost” for IIR. The most important ones for the delay calculations are a1 and a2 as they form the polar pair. For first section, they’re given as:

𝑎1 = −1.771362 and 𝑎2 = 0.903809  

(Coefficients are stored as 16-bit integers and have much higher values than the above. You obtain the value by dividing the stored coefficient value with 16384 for 𝑎1 and 𝑎2 )  

𝑟 = √𝑎2 and 𝑐𝑜𝑠(𝛩) = −𝑎1 /(2𝑟) = −1.7  

𝑟 = √0.903809 = 0.9507  

𝑐𝑜𝑠(𝜃) = −1.771362/(2 ∗ 0.9507) = 0.9316  

𝜃 = 𝑎𝑟𝑐𝑐𝑜𝑠(0.9136) = 0.3719 (Used later)  

2 Hz is converted to an angle:  

𝜔 = 2𝜋 ∗ 𝑓/𝑓𝑠 = 2𝜋 ∗ 2 𝐻𝑧/104 𝐻𝑧 = 0.1208 𝑟𝑎𝑑  

Delay is now calculated between the polepairs (-θ and +θ) at the 2 Hz frequency, using the formula:  

𝑟 ∗ 𝑐𝑜𝑠(𝜔 − 𝜃) − 𝑟2  

𝜏𝑝𝑜𝑙𝑒 (𝜔 − 𝜃) =                                 2  

1 − 2𝑟 ∗ 𝑐𝑜𝑠(𝜔 − 𝜃) + 𝑟  

0.9507 ∗ 𝑐𝑜𝑠(0.1208 − 0.3719) − 0.95072 = 1 − 2 ∗ 0.9507 ∗ 𝑐𝑜𝑠(0.1208 − 0.3719) + 0.95072 = 0.2749  

𝑟 ∗ 𝑐𝑜𝑠(𝜔 + 𝜃) − 𝑟2  

𝜏𝑝𝑜𝑙𝑒 (𝜔 + 𝜃) = 1 − 2𝑟 ∗ 𝑐𝑜𝑠(𝜔 + 𝜃) + 𝑟2  

0.9507 ∗ 𝑐𝑜𝑠(0.1208 + 0.3719) − 0.95072 = 1 − 2 ∗ 0.9507 ∗ 𝑐𝑜𝑠(0.1208 + 0.3719) + 0.95072 = −0.2897  

The filter delay can be calculated by adding the two pole pairs together.  

𝜏𝑠𝑒𝑐𝑡𝑖𝑜𝑛 = 𝜏𝑝𝑜𝑙𝑒 (𝜔 − 𝜃) + 𝜏𝑝𝑜𝑙𝑒 (𝜔 + 𝜃) + 1 = 0.2749 − 0.2897 + 1 = 0.9852 𝑠𝑎𝑚𝑝𝑙𝑒𝑠  

The +1 comes from the b-coefficients since they’re describing the filter zeros (frequencies where output becomes 0) around the poles. For an elliptic filter, all zeros lie on the unit circle r=1). As b0 and b2 have the same value (see IIR coefficient file), there’s symmetry which puts filter zeros exactly on the line of the polar circle.  

Exact same calculations are done for section 2 where the a coefficient values are:

𝑎1 = −1.660339 and 𝑎2 = 0.712158  

The section delay  

𝜏𝑠𝑒𝑐𝑡𝑖𝑜𝑛 = 4.7559 + 0.9325 + 1 = 6.6884 𝑠𝑎𝑚𝑝𝑙𝑒𝑠  

Total filter delay is therefore:  

𝜏𝑡𝑜𝑡𝑎𝑙 = 𝜏𝑠𝑒𝑐𝑡𝑖𝑜𝑛1 + 𝜏𝑠𝑒𝑐𝑡𝑖𝑜𝑛2 = 0.9852 + 6.6884 = 7.6737 𝑠𝑎𝑚𝑝𝑙𝑒𝑠  

Converted to time  

𝑡 = 𝜏𝑡𝑜𝑡𝑎𝑙 /𝑓𝑠 = 7.6737 𝑠𝑎𝑚𝑝𝑙𝑒𝑠 /104 𝐻𝑧 = 73.78 𝑚𝑠  

Using above calculations, the delay can be investigated to show that the delay increases nonlinearly as Hz increases, highlighting one of the IIR filters weaknesses.  

| Hz | Filter Time Delay [ms] |
| --- | --- |
| 2 Hz | 73.78 |
| 3 Hz | 81.3 |  
| 4 Hz | 84.6 |  
| 5 Hz | 110.5 |  
| 6 Hz | 216.4 |

Delay starts to exponentially increase from 4 Hz to 5 Hz and gets even worse at 6 Hz (Edge of the passband, where the delay time is higher than FIR filter (149 ms). However, as most shapes reach 80% of their energy already under 6 Hz, the IIR delay will not be as bad as the FIR filter (Seen in “Passband & Stopband” section).

### Filter Calculation Cost

FIR:

FIR filter uses 310 samples * 32 weights * 6 IMU channel values = 59520 multiplications.

Every sample is multiplied by the average of the current sample + 31 previous samples. Each sample has 6 IMU channels.  

IIR:

IIR filter uses 310 samples * 10 * 6 IMU channel values = 18600 multiplications.

The 10 multiplication comes from the IIR biquad filter being 4th order.

𝑦[𝑛] = ∑𝐿𝑘=0 𝑏[𝑘] ∗ 𝑥[𝑛 − 𝑘] + ∑𝐿𝑘=0 𝑎[𝑘] ∗ 𝑦[𝑛 − 𝑘] where L is the order.  

There’s both a full form (All coefficients are on one line) or a section split form. The section split form is what Matlab uses by default to split the coefficients into multiple smaller second order equations to keep the filter’s fixed point values numerically safe, at the cost of requiring more multiplications. As 4th order is being used, the biquad equation is split into 2 sections.  

𝑦1 [𝑛] = 𝑏01 𝑥[𝑛] + 𝑏11 𝑥[𝑛 − 1] + 𝑏21 𝑥[𝑛 − 2] + 𝑎11 𝑦1 [𝑛 − 1] + 𝑎21 𝑦1 [𝑛 − 2]  

𝑦2 [𝑛] = 𝑏02 𝑥[𝑛] + 𝑏12 𝑥[𝑛 − 1] + 𝑏22 𝑥[𝑛 − 2] + 𝑎12 𝑦2 [𝑛 − 1] + 𝑎22 𝑦2 [𝑛 − 2]  

Each section has 5 coefficients (3 b’s, 2 a’s) for a total of 10 coefficients to be multiplied with each sample. The 2 sections and 5 multiples is also what’s seen in the coefficient file of the filter. So the IIR filter is cheaper in calculations, which is important for the PCB board, where resources are limited.  

Adding more orders will increase the filter sharpness (Reachable attenuation increases in dB) by having more coefficients, but it will also increase the amount of multiplications and the time of the filter delay so the chosen order is 4th order  

### Stored Values

FIR :

FIR filter stores all the previous 31 samples it uses for averaging.  

IIR:

IIR consists of the following inputs and outputs based on the biquad equation:  
- x[n] is the current input  
- x[n-1] is the previous input 1 sample ago  
- x[n-2] is the previous input 2 samples ago  
- y[n] is the current output  
- y[n-1] is the previous output 1 sample ago  
- y[n-2] is the previous output 2 samples ago  

IIR stores the 4 past values for a sample (2 past inputs and 2 past output). Since there’s two sections, 8 values in total will be stored. Since Direct form II is used for the filter in Matlab, the equation introduces a new internal value for reducing the amount of data stored:

𝑤[𝑛] = 𝑥[𝑛] + 𝑎1 𝑤[𝑛 − 1] + 𝑎2 𝑤[𝑛 − 2]  

The output for the biquad formula is now expressed as:  

𝑦[𝑛] = 𝑏0 𝑤[𝑛] + 𝑏1 𝑤[𝑛 − 1] + 𝑏2 𝑤[𝑛 − 2]  

Where only w[n-1] and w[n-2] are stored so now only 2 values are stored at every section, for a total of 4 values stored.  

IIR is therefore less resource intensive to implement, only requiring order 4, while the FIR filter needs to use 32 taps (Order 31). That means the IIR filter stores 4 values, while the FIR filter stores 31 values.  

## Filter Startup Transient
Filters will not start with sufficient sample data to work properly so the missing data will be replaced with a zero until enough samples have entered the filter. Both filters handle this issue in different ways however

### FIR Startup Transient
FIR filter has a faster settling time than the IIR filter, as it doesn’t use feedback. Its delay is only caused in the beginning due to the fact that the first 31 samples stored in its memory will be zero until enough samples have entered the filter. Once all previous 31 values used don't contain startup zeros anymore, the FIR filter has settled and only works with samples that have data.  

### IIR Startup Transient
IIR filter on the other hand has each output being fed back into its calculation so the effect of startup zeros will always be present inside the calculated coefficients as a small error. Instead it has a tolerance (in %) for how much the effect of the startup zeros should be reduced before the filter is considered out of the transient state. The tolerance is picked by the user based on the needed operation. Common values are 1%, 2% and 5%.  

Since the IMU is constantly running with the filter on, once the PYNQ/PCB has started, the startup transient for both filters will last for a short duration and pass away before the user presses the button for starting a 3 second window to draw shapes.  

### Comparison

<!-- | Low pass FIR | Lowpass IIR |
| --- | --- |
|Feedback | No | Yes |
| Phase Response | Linear | Nonlinear |
| Filter Length/Order | 32 Length | 4th Order |
| Group Delay [samples/ms] | 15.5 samples/149 ms | Depends on Hz (See table for IIR filter in section “Filter Delay”)
| Multiplies per sample | 32 (Current sample value + 31 previous sample values) | 10 * (2 sections * 5 coefficients 𝑏0 , 𝑏1 , 𝑏2 , 𝑎1 , 𝑎2 ) |
| Startup Transient (Dealing with startup zeros) | Gone after enough samples have entered the filter due to no feedback | Influence of startup zeros are never truly gone due to feedback. Settles based on a chosen tolerance level. |


| Matlab Filter Information |
| --- | --- | --- | --- |
| Design Algorithm | Equiripple | Elliptic |
| Design vs Measurement | Design | Measurement | Design | Measurement |
| Sample Rate [Hz] | 104 | 104 | 104 | 104 |
| Passband Edge [Hz] | 6 | 6 | 6 | 6 |
| Stopband Edge [Hz] | 12 | 12 | 12 | 12 |
| 3-dB Point [Hz] | | 7.799 | | 6.4521 |  
| 6-dB Point [Hz] | | 8.7405 | | 6.776 |
| Passband Ripple [dB] | 0.5 | 0.44479 | 0.45 | 0.45235 |
| Stopband Attenuation [dB] | 41 | 40.9904 | 41 | 40.9997 |
|Transition Width [Hz] | | 6 | | 6 | -->

Low-pass FIR vs. Low-pass IIR:

| Parameter | Low pass FIR | Lowpass IIR |
|---|---|---|
| Feedback | No | Yes |
| Phase Response | Linear | Nonlinear |
| Filter Length/Order | 32 Length | 4th Order |
| Group Delay [samples/ms] | 15.5 samples/149 ms | Depends on Hz (See table for IIR filter in section “Filter Delay”) |
| Multiplies per sample | 32 (Current sample value + 31 previous sample values) | 10 (2 sections × 5 coefficients: b₀, b₁, b₂, a₁, a₂) |
| Startup Transient (Dealing with startup zeros) | Gone after enough samples have entered the filter due to no feedback | Influence of startup zeros are never truly gone due to feedback. Settles based on a chosen tolerance level. |

Matlab Filter Information:

| Parameter | FIR Design | FIR Measurement | IIR Design | IIR Measurement |
|---|---|---|---|---|
| Design Algorithm | Equiripple | Equiripple | Elliptic | Elliptic |
| Sample Rate [Hz] | 104 | 104 | 104 | 104 |
| Passband Edge [Hz] | 6 | 6 | 6 | 6 |
| Stopband Edge [Hz] | 12 | 12 | 12 | 12 |
| 3-dB Point [Hz] | | 7.799 | | 6.4521 |
| 6-dB Point [Hz] | | 8.7405 | | 6.776 |
| Passband Ripple [dB] | 0.5 | 0.44479 | 0.45 | 0.45235 |
| Stopband Attenuation [dB] | 41 | 40.9904 | 41 | 40.9997 |
| Transition Width [Hz] | | 6 | | 6 |


Filter sample rate: 104 Hz  

### Conclusion

4th Order IIR filter was chosen as it filters the IMU data at a high enough attenuation while also not requiring a lot of resources due to the amount of multiplications.
