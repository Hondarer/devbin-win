@echo off
REM Keep the comments in ASCII. cmd.exe may run a part of a multibyte comment as a command in code page 65001.
REM Delayed expansion stays disabled so that PATH entries containing an exclamation mark are preserved.
setlocal disabledelayedexpansion

REM Removes the tools bundled with Git from the PATH of the current session.
REM git\bin is kept, because it is normally in the user PATH.

set "SCRIPT_DIR=%~dp0"
set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
REM The folder depends on the Git version, so both ucrt64 and mingw64 are removed.
set "UCRT_PATH=%SCRIPT_DIR%\git\ucrt64\bin"
set "MINGW_PATH=%SCRIPT_DIR%\git\mingw64\bin"
set "USR_PATH=%SCRIPT_DIR%\git\usr\bin"

REM Process each PATH entry in order.
set "NEW_PATH="
set "PATH_CHANGED=0"
for %%i in ("%PATH:;=" "%") do (
    set "CURRENT_ITEM=%%~i"
    call :check_item
)

if %PATH_CHANGED%==1 set "PATH=%NEW_PATH%"
if %PATH_CHANGED%==1 (
    echo MinGW PATH removal completed.
) else (
    echo MinGW PATH was not set.
)

endlocal & set "PATH=%PATH%"
exit /b 0

:check_item
REM Keep the entry unless it is empty or one of the folders to remove.
if not defined CURRENT_ITEM exit /b 0
set "IS_TARGET="
if /i "%CURRENT_ITEM%"=="%UCRT_PATH%" set "IS_TARGET=1"
if /i "%CURRENT_ITEM%"=="%MINGW_PATH%" set "IS_TARGET=1"
if /i "%CURRENT_ITEM%"=="%USR_PATH%" set "IS_TARGET=1"
if defined IS_TARGET set "PATH_CHANGED=1"
if defined IS_TARGET exit /b 0
if defined NEW_PATH set "NEW_PATH=%NEW_PATH%;%CURRENT_ITEM%"
if not defined NEW_PATH set "NEW_PATH=%CURRENT_ITEM%"
exit /b 0
