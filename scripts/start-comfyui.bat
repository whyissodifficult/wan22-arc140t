@echo off
setlocal
chcp 65001 >nul 2>&1
title ComfyUI XPU - Wan 2.2 Video

set "PY=%~dp0python_standalone\python.exe"
set "CF=%~dp0ComfyUI"
set "PORT=8188"

echo ============================================================
echo  ComfyUI XPU  -  Wan 2.2 video mode
echo ------------------------------------------------------------
echo  Flags   : --enable-dynamic-vram --reserve-vram 4
echo  Requires: Shared GPU Memory = 50 percent
echo  Port    : %PORT%
echo ============================================================
echo.

if not exist "%PY%" (
    echo [ERROR] python not found: %PY%
    pause & exit /b 1
)

netstat -ano | findstr ":%PORT%" | findstr LISTENING >nul
if not errorlevel 1 (
    echo [ERROR] Port %PORT% already in use. Run stop-comfyui.bat first.
    pause & exit /b 1
)

echo [1/2] waiting for server on port %PORT% before opening browser ...
start "" /min powershell -NoProfile -WindowStyle Hidden -Command "$p=%PORT%; $t=[Diagnostics.Stopwatch]::StartNew(); while ($t.Elapsed.TotalSeconds -lt 300) { $c=New-Object Net.Sockets.TcpClient; try { $c.Connect('127.0.0.1',$p); $c.Close(); Start-Process ('http://127.0.0.1:'+$p); exit } catch { } finally { try { $c.Close() } catch { } }; Start-Sleep -Milliseconds 800 }; Write-Host 'timeout waiting for port'"

echo [2/2] starting server ...
cd /d "%CF%"
"%PY%" -s main.py --enable-dynamic-vram --reserve-vram 4 --port %PORT%

echo.
echo [exit] server stopped. Press any key.
pause >nul