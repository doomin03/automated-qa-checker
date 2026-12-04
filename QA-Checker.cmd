@echo off
setlocal
set "QA_DESKTOP_DIR=%~dp0"
if exist "%QA_DESKTOP_DIR%automated_qa_desktop.exe" goto open
set "QA_DESKTOP_DIR=%~dp0apps\app\build\windows\x64\runner\Release\"
if exist "%QA_DESKTOP_DIR%automated_qa_desktop.exe" goto open
echo QA Checker Windows Release was not found. Build the desktop app or extract the Windows release.
exit /b 1
:open
start "" /d "%QA_DESKTOP_DIR%." "%QA_DESKTOP_DIR%automated_qa_desktop.exe"
exit /b %errorlevel%
