@echo off
chcp 65001 >nul
cd /d "%~dp0"
del "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\Robo-Achados.vbs" >nul 2>nul
schtasks /delete /tn "Robo Achados (vigia)" /f >nul 2>nul
call PARAR.bat
echo O robo do WhatsApp nao liga mais sozinho. Para voltar: INSTALAR.bat.
pause
