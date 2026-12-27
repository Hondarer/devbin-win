@echo off
setlocal enabledelayedexpansion

REM Keep the comments in ASCII. cmd.exe may run a part of a multibyte comment as a command in code page 65001.
REM Removes the tools bundled with Git from the PATH of the current session.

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
    
    REM Check whether the entry is one of the folders to remove.
    if /i "!CURRENT_ITEM!"=="%UCRT_PATH%" (
        set "PATH_CHANGED=1"
    ) else if /i "!CURRENT_ITEM!"=="%MINGW_PATH%" (
        set "PATH_CHANGED=1"
    ) else if /i "!CURRENT_ITEM!"=="%USR_PATH%" (
        set "PATH_CHANGED=1"
    ) else (
        REM Keep the entry unless it is empty.
        if not "!CURRENT_ITEM!"=="" (
            if defined NEW_PATH (
                set "NEW_PATH=!NEW_PATH!;!CURRENT_ITEM!"
            ) else (
                set "NEW_PATH=!CURRENT_ITEM!"
            )
        )
    )
)

if %PATH_CHANGED%==1 (
    set "PATH=!NEW_PATH!"
    echo MinGW PATH removal completed.
) else (
    echo MinGW PATH was not set.
)

endlocal & set "PATH=%PATH%"
