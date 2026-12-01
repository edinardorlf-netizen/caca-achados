@echo off
chcp 65001 >nul
cd /d "%~dp0"
:laco
if exist DESLIGADO.flag exit /b 0
rem Registro não cresce sem fim: acima de 5 MB vira robo-anterior.log
for %%A in (robo.log) do if %%~zA GTR 5000000 move /y robo.log robo-anterior.log >nul
node atualizar.js >> robo.log 2>&1
node robo.js >> robo.log 2>&1
echo %date% %time% - o robo parou, reiniciando em 10 segundos >> robo.log
ping -n 11 127.0.0.1 >nul
goto laco
