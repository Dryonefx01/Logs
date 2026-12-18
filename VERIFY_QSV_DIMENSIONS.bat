@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Verify visible and coded dimensions of existing QSV MP4 files.
rem Place this BAT beside ffprobe.exe, normally in C:\bin.

set "FFPROBE=%~dp0ffprobe.exe"
set "TESTDIR=%~1"
if not defined TESTDIR set "TESTDIR=%~dp0QSV_DUPFRAMES_QP24_01"

if not exist "%FFPROBE%" (
    echo ERROR: No se encontro ffprobe.exe junto a este BAT.
    echo Ruta esperada: "%FFPROBE%"
    echo Coloca este BAT junto a ffprobe.exe y vuelve a ejecutarlo.
    pause
    exit /b 1
)

if not exist "%TESTDIR%\" (
    echo ERROR: No se encuentra la carpeta de pruebas:
    echo "%TESTDIR%"
    echo Puedes pasar la ruta de la carpeta como primer argumento.
    pause
    exit /b 1
)

set "REPORT=%TESTDIR%\DIMENSION_CHECK.txt"
if exist "%REPORT%" del "%REPORT%" >nul 2>&1

echo Verificacion de dimensiones de archivos MP4
echo Carpeta: "%TESTDIR%"
echo Informe: "%REPORT%"
echo.

call :CHECK "control_A_dup0_15s.mp4"
call :CHECK "candidate_B_dup1_15s.mp4"
call :CHECK "control_C_dup0_15s.mp4"

echo.
echo Verificacion terminada. Resultados:
echo.
type "%REPORT%"
echo.
pause
exit /b 0

:CHECK
if not exist "%TESTDIR%\%~1" (
    echo OMITIDO: no existe %~1
    >>"%REPORT%" echo ===== %~1 =====
    >>"%REPORT%" echo ARCHIVO NO ENCONTRADO
    >>"%REPORT%" echo.
    exit /b 0
)

echo Procesando: %~1
echo ===== %~1 =====>>"%REPORT%"
"%FFPROBE%" -v error -select_streams v:0 -show_entries stream=codec_name,width,height,coded_width,coded_height,pix_fmt,sample_aspect_ratio,display_aspect_ratio,color_range,color_space -of default=noprint_wrappers=1 "%TESTDIR%\%~1" >>"%REPORT%" 2>&1
if errorlevel 1 echo AVISO: ffprobe informo un error con %~1
>>"%REPORT%" echo.
exit /b 0
