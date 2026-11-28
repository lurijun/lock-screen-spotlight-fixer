@echo off
chcp 65001 >nul
echo 正在删除桌面快捷方式...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$p=[Environment]::GetFolderPath('Desktop')+'\锁屏修复工具.lnk'; if (Test-Path $p) { Remove-Item $p -Force; Write-Host '已删除' } else { Write-Host '快捷方式不存在' }"
echo.
pause
