@echo off
setlocal
cd /d "%~dp0"

for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\BrechtSanders.WinLibs.POSIX.UCRT*") do (
    if exist "%%D\mingw64\bin\gcc.exe" set "PATH=%%D\mingw64\bin;%PATH%"
)

if not exist "native\emu_devo8_headless.exe" (
    echo [1/3] Building native emulator firmware for Windows...
    where mingw32-make >nul 2>&1
    if errorlevel 1 (
        echo ERROR: mingw32-make not found. Install WinLibs MinGW-w64.
        goto :fail
    )
    mingw32-make -C native -j4 || goto :fail
)

if not exist "node_modules\.bin\next.cmd" (
    echo [2/3] Installing npm dependencies...
    call npm install --no-audit --no-fund || goto :fail
)

if not exist ".next\BUILD_ID" (
    echo [2.5/3] Building Next.js app...
    call npx next build || goto :fail
)

echo [3/3] Starting emulator server on http://localhost:3000 ...
echo      Close this window (Ctrl+C) to stop the server.
echo.

start /b "" cmd /c "timeout /t 2 /nobreak >nul & start "" http://localhost:3000"
call npm run start
if errorlevel 1 goto :fail
goto :eof

:fail
echo.
echo ERROR: emulator start failed. See the messages above.
pause
endlocal
exit /b 1
