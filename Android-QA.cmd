@echo off
setlocal
if exist "%~dp0runtime\node\node.exe" (
  set "QA_NODE=%~dp0runtime\node\node.exe"
  goto run
)
set "QA_NODE=%~dp0.local\portable-downloads\node-24.18.0\node-v24.18.0-win-x64\node.exe"
if not exist "%QA_NODE%" set "QA_NODE=node"
:run
"%QA_NODE%" "%~dp0scripts\start-android-qa.mjs" %*
if errorlevel 1 (
  if "%~1"=="" pause
  exit /b 1
)
