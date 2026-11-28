Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# 自提权（Reset-AppxPackage 需要管理员）
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$PSCommandPath)
    exit
}

$ErrorActionPreference = 'Continue'
$ls = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.Windows.ContentDeliveryManager_cw5n1h2txyewy\LocalState'
$logFile = Join-Path $PSScriptRoot '锁屏修复工具.log'
$cspKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'
$polKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
$fixedImage = 'D:\文档\锁屏壁纸.jpg'

function Write-Log([string]$m) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m
    Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8
    if ($script:txtLog) {
        $script:txtLog.AppendText($line + "`r`n")
        $script:txtLog.ScrollToCaret()
    }
}

function Get-Snapshot {
    $assets = @(Get-ChildItem (Join-Path $ls 'Assets') -File -ErrorAction SilentlyContinue).Count
    $staged = @(Get-ChildItem (Join-Path $ls 'StagedAssets') -File -ErrorAction SilentlyContinue).Count
    $rot = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -ErrorAction SilentlyContinue).RotatingLockScreenEnabled
    $csp = (Get-ItemProperty $cspKey -ErrorAction SilentlyContinue).LockScreenImagePath
    $pol = (Get-ItemProperty $polKey -ErrorAction SilentlyContinue).LockScreenImage
    [pscustomobject]@{
        Assets = $assets
        Staged = $staged
        Rotating = $rot
        CSP = $(if ($csp) { '有（写死）' } else { '无' })
        Policy = $(if ($pol) { '有（写死）' } else { '无' })
    }
}

function Update-Status {
    $s = Get-Snapshot
    $script:lblStatus.Text = ("聚焦图片缓存: {0} 张   |   待下载: {1} 张   |   聚焦开关: {2}`r`n组织策略(锁屏图): CSP={3}  Policy={4}" -f $s.Assets, $s.Staged, $s.Rotating, $s.CSP, $s.Policy)
    if ($s.Assets -eq 0) { $script:lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(211, 84, 0) }
    else { $script:lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(39, 174, 96) }
}

function Set-CspImage([string]$img) {
    New-Item -Path $cspKey -Force | Out-Null
    Set-ItemProperty -Path $cspKey -Name LockScreenImagePath -Value $img -Type String
    Set-ItemProperty -Path $cspKey -Name LockScreenImageUrl -Value $img -Type String
    Set-ItemProperty -Path $cspKey -Name LockScreenImageStatus -Value 1 -Type DWord
}

function Remove-CspImage {
    foreach ($n in @('LockScreenImagePath','LockScreenImageUrl','LockScreenImageStatus')) {
        Remove-ItemProperty -Path $cspKey -Name $n -Force -ErrorAction SilentlyContinue
    }
    Remove-ItemProperty -Path $polKey -Name LockScreenImage -Force -ErrorAction SilentlyContinue
}

function Invoke-Pin {
    Write-Log '--- 写死：用固定图覆盖锁屏 ---'
    if (-not (Test-Path -LiteralPath $fixedImage)) {
        [System.Windows.Forms.MessageBox]::Show("固定图不存在：`n$fixedImage", '提示', 'OK', 'Warning') | Out-Null
        return
    }
    Set-CspImage $fixedImage
    Write-Log ('已写死锁屏图: ' + $fixedImage)
    Update-Status
    [System.Windows.Forms.MessageBox]::Show("已写死锁屏固定图。`n`n按 Win+L 验证；不想用了再点「回滚策略」。", '写死完成', 'OK', 'Information') | Out-Null
}

function Invoke-Rollback {
    Write-Log '--- 回滚：删除锁屏写死策略 ---'
    Remove-CspImage
    Update-Status
    Write-Log '回滚完成。设置页的组织管理重启设置页/注销后消失。'
    [System.Windows.Forms.MessageBox]::Show("已回滚锁屏写死策略。`n`n设置页的组织管理重启设置页或注销后会消失。", '回滚完成', 'OK', 'Information') | Out-Null
}

function Invoke-Light {
    Write-Log '--- 轻度：重启 CDPSvc / WpnService ---'
    foreach ($s in @('CDPSvc','WpnService')) {
        try { Restart-Service $s -Force -ErrorAction Stop; Write-Log "已重启 $s" }
        catch { Write-Log ("重启 $s 失败: " + $_.Exception.Message) }
    }
    Update-Status
}

function Invoke-Medium {
    Write-Log '--- 中度：Reset-AppxPackage + 重启服务 ---'
    $pkg = Get-AppxPackage Microsoft.Windows.ContentDeliveryManager -ErrorAction SilentlyContinue
    if ($pkg) {
        try { Reset-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop; Write-Log 'Reset-AppxPackage 成功' }
        catch { Write-Log ('Reset-AppxPackage 失败: ' + $_.Exception.Message) }
    } else { Write-Log '未找到 CDM 包' }
    foreach ($s in @('CDPSvc','WpnService')) {
        try { Restart-Service $s -Force -ErrorAction Stop; Write-Log "已重启 $s" }
        catch { }
    }
    Update-Status
}

function Invoke-Strong {
    Write-Log '--- 强力：中度 + 清空 Assets/StagedAssets ---'
    Invoke-Medium
    foreach ($sub in @('Assets','StagedAssets')) {
        $p = Join-Path $ls $sub
        if (Test-Path $p) {
            Get-ChildItem $p -Force -File -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
            Write-Log "已清空 $sub"
        }
    }
    Update-Status
}

function Invoke-Check {
    $s = Get-Snapshot
    Write-Log ("检查结果：Assets={0} Staged={1}" -f $s.Assets, $s.Staged)
    $msg = "聚焦图片缓存: $($s.Assets) 张`n待下载: $($s.Staged) 张`n`n"
    if ($s.Assets -gt 0) { $msg += "图片已恢复，聚焦应该正常了。" }
    else { $msg += "还没有图片。再等 5-10 分钟，或点「中度修复」再试一次。" }
    [System.Windows.Forms.MessageBox]::Show($msg, '检查结果', 'OK', 'Information') | Out-Null
}

function Invoke-Diagnose {
    Write-Log '========== 诊断开始 =========='
    $snap = Get-Snapshot
    Write-Log ("  Assets={0}  Staged={1}  Rotating={2}" -f $snap.Assets, $snap.Staged, $snap.Rotating)
    Write-Log ("  CSP={0}  Policy={1}" -f $snap.CSP, $snap.Policy)
    foreach ($s in @('CDPSvc','WpnService','AppXSvc','ClipSVC','StateRepository')) {
        $svc = Get-Service $s -ErrorAction SilentlyContinue
        if ($svc) { Write-Log ("  服务 {0} = {1}/{2}" -f $s, $svc.Status, $svc.StartType) }
    }
    $cdm = Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -ErrorAction SilentlyContinue
    Write-Log ("  开关 Rotating={0}  338387={1}  338389={2}" -f $cdm.RotatingLockScreenEnabled, $cdm.'SubscribedContent-338387Enabled', $cdm.'SubscribedContent-338389Enabled')
    $au = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update' -ErrorAction SilentlyContinue
    Write-Log ("  IsOOBEInProgress={0}  AcceleratedInstallRequired={1}" -f $au.IsOOBEInProgress, $au.AcceleratedInstallRequired)
    $lock = Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lock Screen' -ErrorAction SilentlyContinue
    Write-Log ("  SlideshowEnabled={0}  SlideshowSourceDirectoriesSet={1}" -f $lock.SlideshowEnabled, $lock.SlideshowSourceDirectoriesSet)
    $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' -ErrorAction SilentlyContinue
    Write-Log ("  Policy LockScreenImage={0}" -f $pol.LockScreenImage)
    $pol2 = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
    Write-Log ("  DisableLockScreen={0}  NoLockScreen={1}" -f $pol2.DisableLockScreen, $pol2.NoLockScreen)
    foreach ($h in @('fd.api.iris.microsoft.com','arc.msn.com','img-prod-cms-rt-microsoft-com.akamaized.net')) {
        $ok = Test-NetConnection $h -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue
        Write-Log ("  CDN {0} tcp443={1}" -f $h, $ok)
    }
    Write-Log '========== 诊断结束 =========='
}

function Invoke-Repair {
    Write-Log '========== 修复开始 =========='
    try {
        Set-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name RotatingLockScreenEnabled -Value 1 -Type DWord -ErrorAction Stop
        Set-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338387Enabled' -Value 1 -Type DWord -ErrorAction Stop
        Write-Log '  已强制打开聚焦开关'
    } catch { Write-Log ('  开关修复失败: ' + $_.Exception.Message) }

    Remove-CspImage
    foreach ($n in @('DisableLockScreen','NoLockScreen','DisableLockScreenAppNotifications')) {
        Remove-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name $n -Force -ErrorAction SilentlyContinue
    }
    Write-Log '  已清理锁屏策略残留'

    try {
        Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update' -Name IsOOBEInProgress -Value 0 -Type DWord -ErrorAction Stop
        Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update' -Name AcceleratedInstallRequired -Value 0 -Type DWord -ErrorAction Stop
        Write-Log '  已清理 OOBE 脏值'
    } catch { Write-Log ('  OOBE 清理失败: ' + $_.Exception.Message) }

    $pkg = Get-AppxPackage Microsoft.Windows.ContentDeliveryManager -ErrorAction SilentlyContinue
    if ($pkg) {
        try { Reset-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop; Write-Log '  Reset-AppxPackage 成功' }
        catch { Write-Log ('  Reset-AppxPackage 失败: ' + $_.Exception.Message) }
    } else { Write-Log '  未找到 CDM 包' }

    foreach ($sub in @('Assets','StagedAssets','TargetedContentCache')) {
        $p = Join-Path $ls $sub
        if (Test-Path $p) {
            try { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop; Write-Log ("  已清理 " + $sub) }
            catch { Write-Log ("  清理 " + $sub + " 失败: " + $_.Exception.Message) }
        }
    }

    foreach ($s in @('CDPSvc','WpnService','AppXSvc')) {
        try { Restart-Service $s -Force -ErrorAction Stop; Write-Log ("  已重启 " + $s) }
        catch { Write-Log ("  重启 " + $s + " 失败: " + $_.Exception.Message) }
    }
    Update-Status
    Write-Log '========== 修复结束 =========='
}

function Invoke-DiagnoseOnly {
    Invoke-Diagnose
    Update-Status
    [System.Windows.Forms.MessageBox]::Show("诊断完成，详细结果见日志：`n" + $logFile, '诊断', 'OK', 'Information') | Out-Null
}

function Invoke-RepairOnly {
    Invoke-Repair
    [System.Windows.Forms.MessageBox]::Show("修复完成。`n`n请注销或重启，等 5-15 分钟后点「检查结果」。`n`n日志：" + $logFile, '修复', 'OK', 'Information') | Out-Null
}

function Invoke-DiagnoseFix {
    Invoke-Diagnose
    Invoke-Repair
    [System.Windows.Forms.MessageBox]::Show("诊断 + 修复完成。`n`n请注销或重启，等 5-15 分钟后点「检查结果」。`n`n日志：" + $logFile, '完成', 'OK', 'Information') | Out-Null
}

# ---- 界面 ----
$form = New-Object System.Windows.Forms.Form
$form.Text = '锁屏聚焦修复工具'
$form.Size = New-Object System.Drawing.Size(800, 660)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [System.Drawing.Color]::FromArgb(245, 245, 245)

# 窗口图标（不存在则生成一个蓝底白锁）
$iconPath = Join-Path $PSScriptRoot '锁屏修复工具.ico'
if (-not (Test-Path $iconPath)) {
    try {
        $bmp = New-Object System.Drawing.Bitmap 64, 64
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = 'AntiAlias'
        $g.Clear([System.Drawing.Color]::Transparent)
        $bg = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0, 120, 215))
        $g.FillEllipse($bg, 2, 2, 60, 60)
        $w = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
        $g.FillRectangle($w, 22, 32, 20, 16)
        $p = New-Object System.Drawing.Pen ([System.Drawing.Color]::White, 4)
        $g.DrawArc($p, 24, 20, 16, 18, 180, 180)
        $g.Dispose()
        $ico = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
        $fs = [System.IO.File]::Create($iconPath)
        $ico.Save($fs)
        $fs.Close()
        $bmp.Dispose()
    } catch { }
}
if (Test-Path $iconPath) {
    try { $form.Icon = New-Object System.Drawing.Icon($iconPath) } catch { }
}

$font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$bold = New-Object System.Drawing.Font('Microsoft YaHei UI', 14, [System.Drawing.FontStyle]::Bold)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = '一键修复锁屏黑屏'
$lblTitle.Font = $bold
$lblTitle.Location = New-Object System.Drawing.Point(20, 12)
$lblTitle.Size = New-Object System.Drawing.Size(740, 30)
$form.Controls.Add($lblTitle)

$script:lblStatus = New-Object System.Windows.Forms.Label
$script:lblStatus.Location = New-Object System.Drawing.Point(20, 50)
$script:lblStatus.Size = New-Object System.Drawing.Size(750, 50)
$script:lblStatus.Font = $font
$form.Controls.Add($script:lblStatus)

# 第一行：写死 / 回滚 / 检查结果 / 刷新状态
function New-Btn([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, [string]$color, [scriptblock]$action) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.Font = $font
    if ($color) {
        $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml($color)
        $b.ForeColor = [System.Drawing.Color]::White
        $b.FlatStyle = 'Flat'
    }
    $b.Add_Click($action)
    $form.Controls.Add($b)
    return $b
}

New-Btn '写死（固定图）' 20 110 175 36 '#E8A33D' { Invoke-Pin } | Out-Null
New-Btn '回滚策略（删掉写死）' 205 110 175 36 '#8E44AD' { Invoke-Rollback } | Out-Null
New-Btn '检查结果（看修好没）' 390 110 175 36 '#3A7BD5' { Invoke-Check } | Out-Null
New-Btn '刷新状态（重新读数据）' 575 110 175 36 '#17A2B8' { Update-Status } | Out-Null

# 第二行：轻度 / 中度 / 强力
New-Btn '轻度修复（重启服务）' 20 155 230 36 '#27AE60' { Invoke-Light } | Out-Null
New-Btn '中度修复（重置缓存）' 265 155 230 36 '#2980B9' { Invoke-Medium } | Out-Null
New-Btn '强力修复（清空重来）' 510 155 230 36 '#C0392B' { Invoke-Strong } | Out-Null

# 第三行：诊断 / 修复 / 诊断+修复
New-Btn '诊断（只看问题）' 20 200 230 40 '#16A085' { Invoke-DiagnoseOnly } | Out-Null
New-Btn '修复（直接修）' 265 200 230 40 '#D35400' { Invoke-RepairOnly } | Out-Null
New-Btn '诊断 + 修复（推荐）' 510 200 230 40 '#0078D7' { Invoke-DiagnoseFix } | Out-Null

# 日志
$script:txtLog = New-Object System.Windows.Forms.TextBox
$script:txtLog.Multiline = $true
$script:txtLog.ScrollBars = 'Vertical'
$script:txtLog.Location = New-Object System.Drawing.Point(20, 255)
$script:txtLog.Size = New-Object System.Drawing.Size(750, 330)
$script:txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$script:txtLog.ReadOnly = $true
$form.Controls.Add($script:txtLog)

Update-Status
Write-Log ('工具启动。日志: ' + $logFile)

[void]$form.ShowDialog()
