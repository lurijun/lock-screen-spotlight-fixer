@echo off
chcp 65001 >nul
setlocal
set "DIR=%~dp0"
set "PS1=%DIR%锁屏修复工具.ps1"
if not exist "%PS1%" (
    echo 找不到主程序：%PS1%
    pause
    exit /b 1
)
echo 正在创建桌面快捷方式...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ws=New-Object -ComObject WScript.Shell; $lnk=$ws.CreateShortcut([Environment]::GetFolderPath('Desktop')+'\锁屏修复工具.lnk'); $lnk.TargetPath=$env:SystemRoot+'\System32\WindowsPowerShell\v1.0\powershell.exe'; $lnk.Arguments='-NoProfile -ExecutionPolicy Bypass -File \"%PS1%\"'; $lnk.IconLocation=$env:SystemRoot+'\System32\WindowsPowerShell\v1.0\powershell.exe,0'; $lnk.WorkingDirectory='%DIR%'; $lnk.Save(); Write-Host '桌面快捷方式已创建'"
echo.
pause
