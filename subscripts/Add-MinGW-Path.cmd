@echo off
REM Keep the comments in ASCII. cmd.exe may run a part of a multibyte comment as a command in code page 65001.
REM Delayed expansion stays disabled so that PATH entries containing an exclamation mark are preserved.
setlocal disabledelayedexpansion

REM Adds the tools bundled with Git (awk, diff, grep and so on) to the PATH of the current session.
REM They are appended so that the Windows versions of tar, find, sort, curl and so on take precedence.
REM git\bin, which has only bash, git and sh, goes first. Otherwise make may run bash of WSL.

set "SCRIPT_DIR=%~dp0"
set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "GIT_BIN_PATH=%SCRIPT_DIR%\git\bin"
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

if not exist "%GIT_BIN_PATH%\bash.exe" (
    echo Error: Git bash not found: "%GIT_BIN_PATH%\bash.exe"
    echo Please ensure Git is properly installed
    exit /b 1
)

REM Compare each PATH entry as a whole. OTHER_PATH is PATH without empty entries and git\bin.
set "FIRST_ITEM="
set "OTHER_PATH="
set "GIT_BIN_COUNT=0"
set "MINGW_FOUND="
set "USR_FOUND="
for %%i in ("%PATH:;=" "%") do (
    set "CURRENT_ITEM=%%~i"
    call :check_item
)

set "PATH_CHANGED=0"

REM Move git\bin to the front of PATH unless it is already there and not duplicated.
set "GIT_BIN_READY="
if /i "%FIRST_ITEM%"=="%GIT_BIN_PATH%" if %GIT_BIN_COUNT%==1 set "GIT_BIN_READY=1"
if not defined GIT_BIN_READY set "PATH=%GIT_BIN_PATH%;%OTHER_PATH%"
if not defined GIT_BIN_READY set "PATH_CHANGED=1"

REM Append the other folders to PATH. Existing entries are not moved.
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
exit /b 0

:check_item
if not defined CURRENT_ITEM exit /b 0
REM Ignore a trailing backslash only when comparing with git\bin.
set "IS_GIT_BIN="
if /i "%CURRENT_ITEM%"=="%GIT_BIN_PATH%" set "IS_GIT_BIN=1"
if /i "%CURRENT_ITEM%"=="%GIT_BIN_PATH%\" set "IS_GIT_BIN=1"
if not defined FIRST_ITEM set "FIRST_ITEM=%CURRENT_ITEM%"
if defined IS_GIT_BIN set /a GIT_BIN_COUNT+=1 >nul
if defined IS_GIT_BIN exit /b 0
if /i "%CURRENT_ITEM%"=="%MINGW_PATH%" set "MINGW_FOUND=1"
if /i "%CURRENT_ITEM%"=="%USR_PATH%" set "USR_FOUND=1"
if defined OTHER_PATH set "OTHER_PATH=%OTHER_PATH%;%CURRENT_ITEM%"
if not defined OTHER_PATH set "OTHER_PATH=%CURRENT_ITEM%"
exit /b 0
