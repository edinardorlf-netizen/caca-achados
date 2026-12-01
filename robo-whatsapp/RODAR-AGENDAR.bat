@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0AGENDAR.ps1" > "%~dp0agendar.log" 2>&1
