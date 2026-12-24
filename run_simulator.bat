@echo off
rem Opens the PathLume simulator in the browser. Needs Python. Close this window to stop it.
cd /d "%~dp0"
if not exist "simulator_build\index.html" (
  echo The simulator is not built yet. See docs\SIMULATOR.md
  pause
  exit /b 1
)
python tool\simulator_server.py simulator_build
if errorlevel 1 pause
