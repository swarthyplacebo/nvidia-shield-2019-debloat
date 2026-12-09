@echo off
rem Windows wrapper so shield-debloat.ps1 can be tested against the bash mock (needs Git for Windows).
set "GB=%ProgramFiles%\Git\bin\bash.exe"
if not exist "%GB%" set "GB=bash"
"%GB%" "%~dp0mock-adb.sh" %*
