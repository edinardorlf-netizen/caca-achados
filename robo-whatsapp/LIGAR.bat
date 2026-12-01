@echo off
chcp 65001 >nul
cd /d "%~dp0"
if exist DESLIGADO.flag del DESLIGADO.flag
wscript "%~dp0ROBO-OCULTO.vbs"
echo Robo do WhatsApp ligado em segundo plano. Registro: VER-LOG.bat
ping -n 5 127.0.0.1 >nul
