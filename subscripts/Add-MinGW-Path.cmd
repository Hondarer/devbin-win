@echo off
REM Keep the comments in ASCII. cmd.exe may run a part of a multibyte comment as a command in code page 65001.
REM Delayed expansion stays disabled so that PATH entries containing an exclamation mark are preserved.
setlocal disabledelayedexpansion

REM Adds the tools bundled with Git (awk, diff, grep and so on) to the PATH of the current session.
REM They are appended so that the Windows versions of tar, find, sort, curl and so on take precedence.

set "SCRIPT_DIR=%~dp0"
set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "USR_PATH=%SCRIPT_DIR%\git\usr\bin"

REM git.exe is in either ucrt64 or mingw64, depending on the Git version.
REM Check for git.exe itself, because some versions have a mingw64 folder without git.exe.
set "MINGW_PATH="
if exist "%SCRIPT_DIR%\git\mingw64\bin\git.exe" set "MINGW_PATH=%SCRIPT_DIR%\git\mingw64\bin"
if exist "%SCRIPT_DIR%\git\ucrt64\bin\git.exe" set "MINGW_PATH=%SCRIPT_DIR%\git\ucrt64\bin"

REM Check that the folders exist.
if not defined MINGW_PATH (
    echo Error: MinGW path not found: "%SCRIPT_DIR%\git\ucrt64\bin", "%SCRIPT_DIR%\git\mingw64\bin"
    echo Please ensure Git is properly installed
    exit /b 1
)

if not exist "%USR_PATH%" (
    echo Error: usr/bin path not found: "%USR_PATH%"
    echo Please ensure Git is properly installed
    exit /b 1
)

REM Compare each PATH entry as a whole. Existing entries are not moved.
set "MINGW_FOUND="
set "USR_FOUND="
for %%i in ("%PATH:;=" "%") do (
    if /i "%%~i"=="%MINGW_PATH%" set "MINGW_FOUND=1"
    if /i "%%~i"=="%USR_PATH%" set "USR_FOUND=1"
)

REM Append the missing entries to PATH.
set "PATH_CHANGED=0"
if not defined MINGW_FOUND set "PATH=%PATH%;%MINGW_PATH%"
if not defined MINGW_FOUND set "PATH_CHANGED=1"
if not defined USR_FOUND set "PATH=%PATH%;%USR_PATH%"
if not defined USR_FOUND set "PATH_CHANGED=1"

if %PATH_CHANGED%==1 (
    echo MinGW PATH addition completed.
) else (
    echo MinGW PATH already set.
)

endlocal & set "PATH=%PATH%"
