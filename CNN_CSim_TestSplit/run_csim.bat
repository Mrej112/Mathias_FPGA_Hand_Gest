@echo off
rem ====================================================================
rem run_csim.bat - C simulation of the CNN IP on the 1,833-window test split
rem Double-click. Takes a few minutes. Result: last lines of the window,
rem and csim_log.txt + csim_predictions.csv in this folder.
rem No licence needed (C simulation only, no synthesis).
rem ====================================================================
cd /d "%~dp0"
where vitis-run >nul 2>nul && goto run
for %%S in ("C:\AMDDesignTools\2026.1\Vitis\settings64.bat" "C:\Xilinx\2026.1\Vitis\settings64.bat" "C:\Xilinx\Vitis\2026.1\settings64.bat" "D:\AMDDesignTools\2026.1\Vitis\settings64.bat" "D:\Xilinx\2026.1\Vitis\settings64.bat") do (
    if exist %%S ( call %%S & goto run )
)
echo Could not find Vitis 2026.1. Open this file in Notepad and put the path to
echo your Vitis settings64.bat in the list above, or run this from a Vitis terminal.
pause
exit /b 1
:run
call vitis-run --mode hls --csim --config hls_config.cfg --work_dir cnn_csim_work > csim_log.txt 2>&1
type csim_log.txt | findstr /C:"ACCURACY" /C:"Confusion" /C:"circle" /C:"idle" /C:"line" /C:"square" /C:"triangle" /C:"ERROR"
echo.
echo Full log: csim_log.txt
pause
