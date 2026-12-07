@echo off
REM ===========================================================================
REM NetSwitch-DV : run one UVM test with the Vivado simulator (xsim), Windows
REM   run_xsim.bat [TEST] [SEED] [extra xvlog options, e.g. -d BUG_PVID]
REM   set WAVES=1 before running to keep debug info for the waveform viewer
REM ===========================================================================
setlocal EnableDelayedExpansion
cd /d "%~dp0"

where xvlog >nul 2>nul
if errorlevel 1 (
  if defined VIVADO_SETTINGS (
    call "%VIVADO_SETTINGS%"
  ) else (
    set "VS="
    for /d %%D in (C:\Xilinx\Vivado\*) do if exist "%%D\settings64.bat" set "VS=%%D\settings64.bat"
    for /d %%D in (C:\AMDDesignTools\*) do if exist "%%D\Vivado\settings64.bat" set "VS=%%D\Vivado\settings64.bat"
    if defined VS (
      echo Using !VS!
      call "!VS!"
    ) else (
      echo [ERROR] xvlog not found. Open a Vivado command prompt, or
      echo         set VIVADO_SETTINGS=C:\path\to\Vivado\settings64.bat
      exit /b 2
    )
  )
)

set "TEST=%~1"
if "%TEST%"=="" set "TEST=ns_sanity_test"
set "SEED=%~2"
if "%SEED%"=="" set "SEED=1"
set "DEFS=%3 %4 %5 %6 %7 %8"
set "DBG=-debug off"
if "%WAVES%"=="1" set "DBG=-debug typical"
if not exist logs mkdir logs

call xvlog -sv -L uvm -i ../tb -i ../rtl -f files.f %DEFS% -log logs\xvlog.log
if errorlevel 1 goto :fail
call xelab tb_top -L uvm -timescale 1ns/1ps -s ns_snap %DBG% -log logs\xelab.log
if errorlevel 1 goto :fail
call xsim ns_snap -R -testplusarg UVM_TESTNAME=%TEST% -testplusarg UVM_VERBOSITY=UVM_LOW -sv_seed %SEED% -log logs\%TEST%_%SEED%.log

findstr /C:"** TEST PASSED **" logs\%TEST%_%SEED%.log >nul
if errorlevel 1 (
  echo FAIL %TEST% seed=%SEED%  ^(log: sim\logs\%TEST%_%SEED%.log^)
  exit /b 1
)
echo PASS %TEST% seed=%SEED%
exit /b 0

:fail
echo [ERROR] compile/elaboration failed - see sim\logs\xvlog.log and sim\logs\xelab.log
exit /b 2
