@echo off
echo Connecting to Laravel Backend VM...
set "SCRIPT_DIR=%~dp0"
ssh -i "%SCRIPT_DIR%vm_key.pem" -o StrictHostKeyChecking=no busijaye41@35.246.121.148
pause
