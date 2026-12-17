@echo off
setlocal EnableExtensions DisableDelayedExpansion

set "FF=C:\bin\ffmpeg_d3d11_color_caps.exe"
set "OUT=C:\bin\QSV_ASYNC_DEPTH_TEST"

if not exist "%FF%" (
    echo ERROR: No se encuentra "%FF%".
    pause
    exit /b 1
)

if not exist "%OUT%" mkdir "%OUT%"

cls
echo ============================================================
echo   PRUEBA CONTROLADA DE QSV - ASYNC_DEPTH
echo ============================================================
echo.
echo Se compararan async_depth 1, 2 y 4, y se repetira 1 al final.
echo Cada prueba dura 15 segundos.
echo.
echo IMPORTANTE:
echo 1. Reproduce DXGI_reference_60fps.mp4 en pantalla completa.
echo 2. Mantén Moonlight, resolucion y demas ajustes sin cambios.
echo 3. Antes de cada prueba, reinicia el video desde el principio.
echo 4. No muevas ventanas ni cambies de aplicacion durante la captura.
echo.
echo Los registros se guardaran en:
echo %OUT%
echo.
pause

call :RUN_TEST 1 "%OUT%\async_depth_1_first.log"
if errorlevel 1 goto FAILED

echo.
echo Reinicia el video de referencia desde el principio y vuelve a dejarlo
 echo a pantalla completa. Cuando este reproduciendose, continua.
pause

call :RUN_TEST 2 "%OUT%\async_depth_2.log"
if errorlevel 1 goto FAILED

echo.
echo Reinicia nuevamente el video desde el principio y continua.
pause

call :RUN_TEST 4 "%OUT%\async_depth_4.log"
if errorlevel 1 goto FAILED

echo.
echo Reinicia el video una vez mas desde el principio. Esta repeticion
 echo de async_depth 1 nos permitira comprobar la variacion entre pasadas.
pause

call :RUN_TEST 1 "%OUT%\async_depth_1_repeat.log"
if errorlevel 1 goto FAILED

echo.
echo ============================================================
echo   RESUMEN DE LOS CUATRO REGISTROS
echo ============================================================
for %%F in ("%OUT%\async_depth_1_first.log" "%OUT%\async_depth_2.log" "%OUT%\async_depth_4.log" "%OUT%\async_depth_1_repeat.log") do (
    echo.
    echo ---------- %%~nxF ----------
    findstr /C:"DXGI_DIAG_V2 SUMMARY:" /C:"DXGI_DIAG_V2 IMAGE:" /C:"DXGI_DIAG_V2 INTERVALS:" /C:"Output stream #0:0 (video):" /C:"Lsize=" /C:"bench: utime=" "%%~F"
)

echo.
echo PRUEBAS COMPLETADAS.
echo Carpeta: %OUT%
pause
exit /b 0

:RUN_TEST
set "DEPTH=%~1"
set "LOG=%~2"
echo.
echo ============================================================
echo INICIANDO PRUEBA: async_depth=%DEPTH%
echo Registro: %LOG%
echo ============================================================
"%FF%" -hide_banner -loglevel verbose -init_hw_device d3d11va=dx -init_hw_device qsv=qs@dx -filter_hw_device dx -filter_complex "ddagrab=output_idx=0:framerate=60:draw_mouse=1:dup_frames=0,scale_d3d11=format=nv12:matrix=bt709:range=full,hwmap=derive_device=qsv:mode=direct,format=qsv[v]" -map "[v]" -an -c:v h264_qsv -preset veryfast -async_depth %DEPTH% -bf 0 -g 120 -enc_time_base:v filter -fps_mode:v passthrough -t 15 -benchmark -f null NUL > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"
echo %RC%>"%LOG%.exit_code.txt"
echo Resultado de async_depth=%DEPTH%: codigo %RC%
if not "%RC%"=="0" (
    echo ERROR: La prueba fallo. Revisa: %LOG%
    exit /b %RC%
)
exit /b 0

:FAILED
echo.
echo ERROR: La bateria se detuvo por un fallo. Revisa los registros anteriores.
echo Carpeta: %OUT%
pause
exit /b 1
