@echo off
chcp 65001 >nul 2>&1
echo Stopping ComfyUI (python running main.py) ...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$n=0; Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | Where-Object { $_.CommandLine -match 'main.py' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; Write-Host ('  killed pid ' + $_.ProcessId); $n++ }; if ($n -eq 0) { Write-Host '  no ComfyUI process found' }"
echo.
echo Done.
pause >nul