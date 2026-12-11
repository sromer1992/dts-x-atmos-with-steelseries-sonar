@echo off
setlocal
:: DTS X / Atmos with Sonar -- setup launcher -- double-click me!
:: The dashboard runs as your user; individual operations elevate if needed.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Setup.ps1"
exit /b %errorlevel%
