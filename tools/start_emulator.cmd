@echo off
setlocal
set "EMU=C:\Users\omkar\AppData\Local\Android\Sdk\emulator\emulator.exe"
if not exist "%EMU%" (
  echo Emulator binary not found at "%EMU%"
  exit /b 1
)
start "SwiftRide_Lite" "%EMU%" -avd SwiftRide_Lite -no-boot-anim -gpu auto -no-audio %*
echo Launched SwiftRide_Lite emulator.
