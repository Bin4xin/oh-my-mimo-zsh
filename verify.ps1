<#
.SYNOPSIS
    oh-my-mimo-zsh —— Windows 验证脚本
.DESCRIPTION
    与 Linux 版 verify.sh 对应：5 步核心 + 附加检查，全部打印真实命令与真实输出。
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:Pass = 0
$script:Fail = 0

function Write-Head { param($m) Write-Host "── $m ──" -ForegroundColor Cyan }
function Write-Ok   { param($m) Write-Host "  [PASS] $m" -ForegroundColor Green; $script:Pass++ }
function Write-Bad  { param($m) Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:Fail++ }
function Write-Info { param($m) Write-Host "[oh-my-mimo-zsh] $m" -ForegroundColor Cyan }

Write-Host ''
Write-Head '步骤 1/5：starship 版本'
$star = Get-Command starship -ErrorAction SilentlyContinue
if ($star) {
    $v = (starship --version) -split "`n" | Select-Object -First 1
    Write-Host "    $v"
    Write-Host "    路径: $($star.Source)"
    Write-Ok "starship 可用: $v"
} else {
    Write-Bad 'starship 未安装或不在 PATH'
}

Write-Head '步骤 2/5：zsh（可选）'
$zsh = Get-Command zsh -ErrorAction SilentlyContinue
if ($zsh) {
    Write-Host "    $($zsh.Source)"
    Write-Host "    $(zsh --version)"
    Write-Ok 'zsh 可用'
} else {
    Write-Host '    未检测到 zsh（PowerShell 已可正常使用 starship）'
    Write-Ok 'zsh 非必需项，跳过'
}

Write-Head '步骤 3/5：JetBrainsMonoNL Nerd Font Mono 字族'
$fontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$regPath = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$regName = 'JetBrainsMonoNL Nerd Font Mono (TrueType)'
$reg = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
$registered = $false
if ($reg -and ($reg.PSObject.Properties.Name -contains $regName)) {
    $registered = $true
    Write-Host "    注册表: $regName -> $($reg.$regName)"
}
$files = @(Get-ChildItem -Path $fontDir -Filter 'JetBrainsMonoNLNerdFontMono-*.ttf' -ErrorAction SilentlyContinue)
Write-Host "    字体文件: $($files.Count) 个"
if ($files.Count -gt 0) { Write-Host "    示例: $($files[0].Name)" }
if ($registered -and $files.Count -gt 0) {
    Write-Ok "目标字族已安装并注册（$($files.Count) 个字面）"
} else {
    Write-Bad '未检测到已注册的 JetBrainsMonoNL Nerd Font Mono'
}

Write-Head '步骤 4/5：STARSHIP_CONFIG'
$cfg = $env:STARSHIP_CONFIG
if (-not $cfg) {
    $candidate = Join-Path $env:USERPROFILE '.config\starship.toml'
    if (Test-Path $candidate) { $cfg = $candidate }
}
Write-Host "    $cfg"
if ($cfg -and (Test-Path $cfg)) {
    Write-Ok 'STARSHIP_CONFIG 指向有效文件'
} else {
    Write-Bad 'STARSHIP_CONFIG 无效'
}

Write-Head '步骤 5/5：随机标语脚本'
$sloganScript = Join-Path $env:USERPROFILE '.config\starship\random-slogan.ps1'
if (Test-Path $sloganScript) {
    # BOM 检查：没有 BOM 时 PS 5.1 会按系统 ANSI 码页解码，中文/emoji 变乱码
    $bytes = [System.IO.File]::ReadAllBytes($sloganScript)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    if ($hasBom) {
        Write-Ok '标语脚本已保存为 UTF-8 + BOM（PS 5.1 可正确解析中文与 emoji）'
    } else {
        Write-Bad '标语脚本缺少 UTF-8 BOM（PS 5.1 会按 ANSI 码页解码导致乱码）'
    }
    try {
        $psExe = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh' } else { 'powershell' }
        $out = (& $psExe -NoProfile -ExecutionPolicy Bypass -File $sloganScript) -join "`n"
        Write-Host "    $out"
        if ($out -like '*•*') { Write-Ok '标语脚本输出正常' } else { Write-Bad '标语脚本输出异常' }
    } catch {
        Write-Bad "标语脚本执行失败: $($_.Exception.Message)"
    }
} else {
    Write-Bad "$sloganScript 不存在"
}

Write-Head '附加 A：starship 配置可解析'
$tmpDir = [IO.Path]::GetTempPath()
$errFile = Join-Path $tmpDir 'omm-verify-err.txt'
$outFile = Join-Path $tmpDir 'omm-verify-out.txt'
$p = Start-Process -FilePath 'starship' -ArgumentList 'print-config' -NoNewWindow -Wait -PassThru `
     -RedirectStandardOutput $outFile -RedirectStandardError $errFile
if ($p.ExitCode -eq 0) {
    Write-Ok 'starship print-config 退出码 0'
    if ((Get-Item $errFile -ErrorAction SilentlyContinue).Length -gt 0) {
        Write-Host '    stderr:'
        Get-Content $errFile | ForEach-Object { Write-Host "      $_" }
        Write-Bad '解析过程有 stderr 输出'
    } else {
        Write-Ok '解析过程无 WARN/ERROR'
    }
} else {
    Write-Bad "starship print-config 退出码 $($p.ExitCode)"
}

Write-Head '附加 B：PowerShell profile'
$profiles = @(
    (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
    (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
)
$hit = $false
foreach ($pr in $profiles) {
    if (Test-Path $pr) {
        $c = Get-Content $pr -Raw
        if ($c -match 'starship init powershell') { $hit = $true }
        Write-Host "    $pr  (starship init: $($c -match 'starship init powershell'))"
    }
}
if ($hit) { Write-Ok 'profile 已包含 starship init powershell' } else { Write-Bad 'profile 未包含 starship init powershell' }

Write-Head '附加 C：提示符渲染（去掉 ANSI）'
if ($star) {
    # 注意：starship 1.28 的 `prompt` 子命令不接受位置参数（旧写法 `starship prompt powershell`
    # 会报 "unexpected argument 'powershell' found" 并输出空）。shell 由 STARSHIP_SHELL 自动推断。
    $raw = & starship prompt 2>$null
    $esc = [char]27   # ESC，PowerShell 5.1 没有 `e 转义
    $txt = ($raw -join "`n") -replace "$esc\[[0-9;]*[A-Za-z]", ''
    $txt | ForEach-Object { if ($_.Trim()) { Write-Host "    $_" } }
    if ($txt -match '❯❯❯') {
        Write-Ok '提示符渲染成功（字符模块 [❯❯❯] 存在）'
    } else {
        Write-Bad '提示符渲染异常'
    }
} else {
    Write-Bad 'starship 不可用，跳过渲染检查'
}

Write-Head '附加 D：标语模块渲染（custom.random_slogan 回归检查）'
# 历史故障：custom 模块命令失败 / 超时 / stdout 为空时，starship 只渲染出两个空格，
# explain 里表现为 `"  "`，看上去「标语模块空白」。这里直接检查真实提示符里有没有标语。
if ($star) {
    $raw2 = & starship prompt 2>$null
    $esc2 = [char]27
    $txt2 = ($raw2 -join "`n") -replace "$esc2\[[0-9;]*[A-Za-z]", ''
    if ($txt2 -match '•') {
        Write-Ok '标语模块已渲染（提示符中出现 • 标记）'
    } else {
        Write-Bad '标语模块为空：custom.random_slogan 没有输出'
        Write-Host '    排查：'
        Write-Host '      1) starship print-config 看 [custom.random_slogan] 的 command 是否为真实路径'
        Write-Host '      2) 手工执行该 command，确认 stdout 非空且退出码为 0'
        Write-Host '      3) 确认根级 command_timeout 足够（Windows 上 PowerShell 冷启动约 300-500ms）'
    }
} else {
    Write-Bad 'starship 不可用，跳过标语渲染检查'
}

Write-Host ''
Write-Info "结果: PASS=$script:Pass  FAIL=$script:Fail"
if ($script:Fail -gt 0) { exit 1 }
exit 0
