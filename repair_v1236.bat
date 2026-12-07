@echo off
chcp 65001 >nul
title IPS4MCO - восстановление (актуальная версия v1.2.37)
setlocal
set "APP=%~dp0"
set "ZIP=%APP%v1237.zip"
set "TMP=%APP%_v1237"
set "URL=https://github.com/discojumpernew/test/releases/download/v1.2.37/IPS4MCO-windows.zip"

echo ============================================
echo  IPS4MCO - восстановление v1.2.37
echo  (файл называется v1236, но ставит актуальную v1.2.37)
echo  Папка программы: %APP%
echo ============================================
echo.
echo  Статичная картинка на заставке вместо видео.
echo  Настройки кнопок и ID поста (папка config) не трогаются.
echo.
echo  Закрываю зависший IPS4MCO, если он есть...
taskkill /F /IM IPS4MCO.exe >nul 2>&1
timeout /T 2 /NOBREAK >nul

echo [1/4] Скачиваю релиз v1.2.37...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; ^
   Invoke-WebRequest -Uri '%URL%' -OutFile '%ZIP%' -UseBasicParsing"
if errorlevel 1 goto FAIL
if not exist "%ZIP%" goto FAIL
for %%F in ("%ZIP%") do if %%~zF LSS 100000 goto FAIL

echo [2/4] Распаковываю...
if exist "%TMP%" rmdir /S /Q "%TMP%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "Expand-Archive -Path '%ZIP%' -DestinationPath '%TMP%' -Force"
if errorlevel 1 goto FAIL
if not exist "%TMP%\IPS4MCO.exe" goto FAIL

echo [3/4] Копирую файлы (папка config с ID поста НЕ трогаю)...
robocopy "%TMP%" "%APP%" /E /IS /IT /XD config /XF v1236.zip v1237.zip repair_v1236.bat repair_v1237.bat /NFL /NDL /NJH /NJS /NP
if errorlevel 8 goto FAIL

echo [4/4] Чищу временные файлы и запускаю терминал...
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
