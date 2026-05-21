@echo off
:: Portable SSH connection script for Windows
set "SCRIPT_DIR=%~dp0"
ssh -i "%SCRIPT_DIR%.ssh\gcp_rsa" -o StrictHostKeyChecking=no busijaye41@35.246.121.148
pause
