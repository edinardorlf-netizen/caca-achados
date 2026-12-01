@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo desligado > DESLIGADO.flag
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0PARAR.ps1"
echo Robo do WhatsApp parado. Nao volta sozinho (nem reiniciando) ate usar LIGAR.bat.
echo (O robo de lances do LicitaPro continua rodando.)
pause
