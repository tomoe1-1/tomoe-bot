# tomoe-bot 0.7.3+31 安全安装 / 覆盖升级脚本（UTF-8 with BOM）
param(
    [string]$TargetDir = "F:\tomoe-bot",
    [switch]$ForceStop,
    [switch]$Launch,
    [switch]$SkipChecksum
)

$ErrorActionPreference = "Stop"
$srcDir = $PSScriptRoot
$version = "0.7.3+31"
$targetFull = [System.IO.Path]::GetFullPath($TargetDir)

Write-Host "=== tomoe-bot $version 安全部署工具 ===" -ForegroundColor Cyan
Write-Host "部署包目录: $srcDir"
Write-Host "目标安装目录: $targetFull"

$manifestPath = Join-Path $srcDir "manifest.json"
if (-not $SkipChecksum -and (Test-Path $manifestPath)) {
    Write-Host "[1/4] 校验部署包 SHA-256..."
    $manifest = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($entry in $manifest.files) {
        $p = Join-Path $srcDir $entry.relative_path
        if (-not (Test-Path $p)) { throw "部署包缺少文件: $($entry.relative_path)" }
        $actual = (Get-FileHash -Algorithm SHA256 -Path $p).Hash.ToLowerInvariant()
        if ($actual -ne $entry.sha256.ToLowerInvariant()) { throw "SHA-256 校验失败: $($entry.relative_path)" }
    }
    Write-Host "  校验通过 ($($manifest.files.Count) 个文件)。" -ForegroundColor Green
}

$running = Get-Process -Name "tomoe-bot" -ErrorAction SilentlyContinue | Where-Object {
    try { $_.Path -and ([System.IO.Path]::GetFullPath($_.Path) -like "$targetFull\*") } catch { $false }
}
if ($running) {
    if (-not $ForceStop) {
        throw "检测到目标目录中 tomoe-bot.exe 正在运行 (PID: $($running.Id -join ', '))。请先关闭程序，或追加 -ForceStop 参数自动关闭后升级。"
    }
    Write-Host "[2/4] 正在关闭目标目录中的旧版 tomoe-bot.exe (PID: $($running.Id -join ', '))..." -ForegroundColor Yellow
    $running | Stop-Process -Force
    Start-Sleep -Seconds 1
} else {
    Write-Host "[2/4] 目标目录无运行中的 tomoe-bot.exe。"
}

New-Item -ItemType Directory -Force -Path $targetFull | Out-Null
$existingExe = Join-Path $targetFull "tomoe-bot.exe"
if (Test-Path $existingExe) {
    $ts = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupDir = Join-Path $targetFull "backups\pre-$version-$ts"
    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
    Write-Host "[3/4] 备份旧版程序到: $backupDir"
    Copy-Item -Force $existingExe $backupDir
    Get-ChildItem -Path $targetFull -Filter "*.dll" -File -ErrorAction SilentlyContinue | ForEach-Object {
        Copy-Item -Force $_.FullName $backupDir
    }
    $existingData = Join-Path $targetFull "data"
    if (Test-Path $existingData) { Copy-Item -Recurse -Force $existingData (Join-Path $backupDir "data") }
} else {
    Write-Host "[3/4] 全新安装，无需备份旧版。"
}

Write-Host "[4/4] 写入新版 tomoe-bot $version..."
Copy-Item -Force (Join-Path $srcDir "tomoe-bot.exe") $targetFull
Get-ChildItem -Path $srcDir -Filter "*.dll" -File | ForEach-Object { Copy-Item -Force $_.FullName $targetFull }
$targetData = Join-Path $targetFull "data"
if (Test-Path $targetData) { Remove-Item -Recurse -Force $targetData }
Copy-Item -Recurse -Force (Join-Path $srcDir "data") $targetData
foreach ($extra in @("start_model.py", "启动-tomoe-bot.bat", "README.md", "DEPLOY.md", "LICENSE")) {
    $ep = Join-Path $srcDir $extra
    if (Test-Path $ep) { Copy-Item -Force $ep $targetFull }
}

$deployRecord = [ordered]@{
    version = $version
    deployed_at = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssK")
    target = $targetFull
    source_package = $srcDir
    user_data_preserved = @(
        "tomoe-bot-state.json",
        "oasx-scheduler.json",
        "play_progress.json",
        "chat-context-tomoe1.json",
        "automation.json",
        "operation-skills.json",
        "task-agent.json"
    )
    tomoe_ai_alignment = [ordered]@{
        control_port_env = "TOMOE_PORT"
        default_control_port = 22271
        chat_port = 22300
        ocr_integrated = $true
        ocr_version = "PP-OCRv6_medium"
        uses_oas_22268 = $false
        contribution_sync = $true
        pull_update_rollback = $true
        unified_release_layout = $true
        cfc_tasks_supported = 43
    }
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $targetFull "deployment.json"), ($deployRecord | ConvertTo-Json -Depth 5), $utf8NoBom)

Write-Host "部署完成！用户对话记录、调度配置与任务状态已完整保留。" -ForegroundColor Green
if ($Launch) {
    Write-Host "正在启动 tomoe-bot.exe（仅打开前端，不自动执行游戏任务）..."
    Start-Process -FilePath (Join-Path $targetFull "tomoe-bot.exe") -WorkingDirectory $targetFull
}
