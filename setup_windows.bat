@echo off
echo ====================================================================
echo 🧹 Cleaning up generated files and absolute paths tied to the previous PC...
echo ====================================================================

:: Remove IDE and build folders that tie the project to a specific PC
for /d /r . %%d in (.dart_tool, build) do @if exist "%%d" rd /s /q "%%d"
del /s /q .flutter-plugins .flutter-plugins-dependencies local.properties >nul 2>&1

:: Clean up iOS specific directories (even though this is Windows, it's good for cleanliness)
for /d /r . %%d in (ios\Pods, ios\.symlinks) do @if exist "%%d" rd /s /q "%%d"
del /s /q ios\Podfile.lock >nul 2>&1

echo.
echo 📦 Restoring packages for packages\core...
cd packages\core
call flutter clean
call flutter pub get
cd ..\..

echo.
echo 📦 Restoring packages for apps\driver_app...
cd apps\driver_app
call flutter clean
call flutter pub get
cd ..\..

echo.
echo 📦 Restoring packages for apps\passenger_app...
cd apps\passenger_app
call flutter clean
call flutter pub get
cd ..\..

echo.
echo ✅ Done! The project is now configured for this device and ready to build/run.
pause
