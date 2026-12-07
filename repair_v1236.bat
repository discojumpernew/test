@echo off
chcp 65001 >nul
title IPS4MCO - восстановление v1.2.36
setlocal
set "APP=%~dp0"
set "ZIP=%APP%v1236.zip"
set "TMP=%APP%_v1236"
set "URL=https://github.com/discojumpernew/test/releases/download/v1.2.36/IPS4MCO-windows.zip"

echo ============================================
echo  IPS4MCO - восстановление v1.2.36
echo  Папка программы: %APP%
echo ============================================
echo.
echo  ВАЖНО: перед запуском закройте IPS4MCO
echo  (Диспетчер задач - завершить процесс), если он висит.
echo.
pause

echo [1/4] Скачиваю релиз v1.2.36...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; ^
   Invoke-WebRequest -Uri '%URL%' -OutFile '%ZIP%' -UseBasicParsing"
if errorlevel 1 goto FAIL
if not exist "%ZIP%" goto FAIL

echo [2/4] Распаковываю...
if exist "%TMP%" rmdir /S /Q "%TMP%"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "Expand-Archive -Path '%ZIP%' -DestinationPath '%TMP%' -Force"
if errorlevel 1 goto FAIL
if not exist "%TMP%\IPS4MCO.exe" goto FAIL

echo [3/4] Копирую файлы (config с ID поста НЕ трогаю)...
robocopy "%TMP%" "%APP%" /E /IS /IT /XD config /XF v1236.zip repair_v1236.bat /NFL /NDL /NJH /NJS /NP
if errorlevel 8 goto FAIL

echo [4/4] Удаляю временные файлы и запускаю terminates...
del /F /Q "%ZIP%" >nul 2>&1
rmdir /S /Q "%TMP%" >nul 2>&1
start "" "%APP%IPS4MCO.exe"
echo.
echo ГОТОВО. Если опять ничего не открылось - пришлите startup.log
echo из папки программы.
pause
exit /b 0

:FAIL
echo.
echo ОШИБКА восстановления. Проверьте интернет и права на папку.
pause
exit /b 1
