@echo off
setlocal
chcp 65001 >nul 2>&1
title ComfyUI XPU - Wan 2.2 video

REM ---- locate ComfyUI root --------------------------------------------
REM This script may live either in the ComfyUI portable root or in a
REM scripts\ subfolder of some other repo. Probe both, plus an explicit
REM COMFY_ROOT override, before giving up.
set "HERE=%~dp0"
set "ROOT="

if defined COMFY_ROOT if exist "%COMFY_ROOT%\python_standalone\python.exe" set "ROOT=%COMFY_ROOT%"
if not defined ROOT if exist "%HERE%python_standalone\python.exe" set "ROOT=%HERE%"
if not defined ROOT if exist "%HERE%..\python_standalone\python.exe" set "ROOT=%HERE%..\"
if not defined ROOT if exist "%HERE%..\..\python_standalone\python.exe" set "ROOT=%HERE%..\..\"

if not defined ROOT (
    echo [ERROR] cannot locate python_standalone\python.exe
    echo         looked in:
    echo           %HERE%
    echo           %HERE%..\
    echo         set COMFY_ROOT to your ComfyUI portable folder and retry,
    echo         e.g.  set COMFY_ROOT=D:\ComfyUI\ComfyUI_Windows_portable
    pause & exit /b 1
)

set "PY=%ROOT%python_standalone\python.exe"
set "CF=%ROOT%ComfyUI"
set "PORT=8188"

echo ============================================================
echo  ComfyUI XPU  -  Wan 2.2 video mode
echo ------------------------------------------------------------
echo  root     : %ROOT%
echo  python   : %PY%
echo  flags    : --enable-dynamic-vram --reserve-vram 4
echo  requires : Shared GPU Memory = 50 percent
echo  port     : %PORT%
echo ============================================================
echo.

if not exist "%CF%\main.py" (
    echo [ERROR] main.py not found under %CF%
    pause & exit /b 1
)

REM exact match: ":8188 " as a column, not a substring of ":81880"
netstat -ano | findstr /R /C:":%PORT% .*LISTENING" >nul
if not errorlevel 1 (
    echo [ERROR] port %PORT% already in use. Run stop-comfyui.bat first.
    pause & exit /b 1
)

echo [1/2] waiting for port %PORT% before opening the browser ...
start "" /min powershell -NoProfile -WindowStyle Hidden -Command "$p=%PORT%; $t=[Diagnostics.Stopwatch]::StartNew(); while ($t.Elapsed.TotalSeconds -lt 300) { $c=New-Object Net.Sockets.TcpClient; try { $c.Connect('127.0.0.1',$p); $c.Close(); Start-Process ('http://127.0.0.1:'+$p); exit } catch { } finally { try { $c.Close() } catch { } }; Start-Sleep -Milliseconds 800 }; Write-Host 'timeout waiting for port'"

echo [2/2] starting server ...
cd /d "%CF%"
"%PY%" -s main.py --enable-dynamic-vram --reserve-vram 4 --port %PORT%

echo.
echo [exit] server stopped. Press any key.
pause >nul