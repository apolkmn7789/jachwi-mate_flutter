@echo off
setlocal
chcp 65001 >nul
pushd "%~dp0"
set "DART=.tooling\flutter\bin\cache\dart-sdk\bin\dart.exe"
if not exist "%DART%" set "DART=dart"
"%DART%" tool\check.dart --interactive
if errorlevel 1 pause
popd
