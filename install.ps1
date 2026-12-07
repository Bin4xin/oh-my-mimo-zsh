<#
.SYNOPSIS
    oh-my-mimo-zsh —— Windows 一键部署（starship + JetBrainsMonoNL Nerd Font Mono + 随机标语）

.DESCRIPTION
    全程非交互（winget / scoop / choco 均带静默与同意参数）。
    GitHub 资产按代理顺序回退：ghfast.top -> gh-proxy.com -> ghproxy.net -> 直连。

.PARAMETER NoVerify
    安装后不自动执行 verify.ps1
.PARAMETER NoFont
    跳过字体安装
.PARAMETER NoTerminal
    不改 Windows Terminal 默认配置
#>
[CmdletBinding()]
param(
    [switch]$NoVerify,
    [switch]$NoFont,
    [switch]$NoTerminal
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$FilesDir  = Join-Path $ScriptDir 'files'
$TS        = Get-Date -Format 'yyyyMMdd-HHmmss'

# GitHub 代理优先级（实测 ghfast.top 最快）
$Proxies   = @('https://ghfast.top/', 'https://gh-proxy.com/', 'https://ghproxy.net/', '')
$NfVersions = @('v3.5.1', 'v3.2.1', 'v3.0.2', 'v2.3.3')
# JetBrainsMonoNL.zip 在所有版本中都不存在，JetBrainsMono.zip 内含目标字族
$NfAssets  = @('JetBrainsMonoNL.zip', 'JetBrainsMono.zip')

function Write-Log  { param($m) Write-Host "[oh-my-mimo-zsh] $m" -ForegroundColor Cyan }
function Write-Ok   { param($m) Write-Host "  [OK] $m" -ForegroundColor Green }
function Write-Warn { param($m) Write-Host "  [!]  $m" -ForegroundColor Yellow }
function Write-Err  { param($m) Write-Host "  [X]  $m" -ForegroundColor Red }

# ---------------------------------------------------------------------------
# 编码辅助
#   .ps1 必须落成「UTF-8 + BOM」：Windows PowerShell 5.1 读取无 BOM 的脚本时
#   会按系统 ANSI 码页（简体中文 = GBK）解码，中文与 emoji 全变乱码。
#   .toml 必须落成「UTF-8 无 BOM」：starship 用的 TOML 解析器不认 BOM。
# ---------------------------------------------------------------------------
function Read-Utf8Text {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8Text {
    param([string]$Path, [string]$Text, [bool]$Bom = $true)
    $enc = [System.Text.UTF8Encoding]::new($Bom)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

# 复制文件并强制落成 UTF-8 + BOM（内容按 UTF-8 原样读取，不做二次转换）
function Copy-Utf8WithBom {
    param([string]$Src, [string]$Dst)
    $text = Read-Utf8Text $Src
    Write-Utf8Text $Dst $text $true
}

# 追加内容到已有文件，沿用该文件原本的编码（避免把 UTF-16 的 profile 写坏）
function Append-ToFile {
    param([string]$Path, [string]$Text)
    if (-not (Test-Path $Path)) {
        Write-Utf8Text $Path $Text $true
        return
    }
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $enc = $null
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $enc = [System.Text.Encoding]::Unicode            # UTF-16 LE
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        $enc = [System.Text.Encoding]::BigEndianUnicode   # UTF-16 BE
    } elseif ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $enc = [System.Text.UTF8Encoding]::new($true)     # UTF-8 + BOM
    } else {
        $enc = [System.Text.UTF8Encoding]::new($false)    # UTF-8 无 BOM
    }
    $cur = [System.IO.File]::ReadAllText($Path, $enc)
    [System.IO.File]::WriteAllText($Path, $cur + $Text, $enc)
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------------------------------------------------------------- 平台检测
if ($env:OS -ne 'Windows_NT') {
    Write-Err "本脚本仅支持 Windows；Linux 请用 install.sh"
    exit 2
}
Write-Log "平台: Windows $((Get-CimInstance Win32_OperatingSystem).Caption)  架构: $env:PROCESSOR_ARCHITECTURE"

# ---------------------------------------------------------------- starship
function Install-Starship {
    if (Get-Command starship -ErrorAction SilentlyContinue) {
        Write-Ok "starship 已存在: $((starship --version) -split "`n" | Select-Object -First 1)"
        return $true
    }

    # 1) winget（静默 + 自动同意协议）
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Write-Log '尝试 winget 安装 starship ...'
        & winget install --id Starship.Starship -e --silent --disable-interactivity `
            --accept-source-agreements --accept-package-agreements 2>&1 | Out-Null
        if (Get-Command starship -ErrorAction SilentlyContinue) {
            Write-Ok 'winget 安装成功'; return $true
        }
    }
    # 2) scoop
    if (Get-Command scoop -ErrorAction SilentlyContinue) {
        Write-Log '尝试 scoop 安装 starship ...'
        & scoop install starship 2>&1 | Out-Null
        if (Get-Command starship -ErrorAction SilentlyContinue) {
            Write-Ok 'scoop 安装成功'; return $true
        }
    }
    # 3) choco
    if (Get-Command choco -ErrorAction SilentlyContinue) {
        Write-Log '尝试 choco 安装 starship ...'
        & choco install starship -y --no-progress 2>&1 | Out-Null
        if (Get-Command starship -ErrorAction SilentlyContinue) {
            Write-Ok 'choco 安装成功'; return $true
        }
    }
    # 4) 官方预编译包（走代理）
    $dest = Join-Path $env:USERPROFILE '.local\bin'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("starship-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        $api = $null
        foreach ($p in $Proxies) {
            if (-not $p) { continue }
            try {
                $api = Invoke-RestMethod -Uri "${p}https://api.github.com/repos/starship/starship/releases/latest" `
                       -Headers @{ 'User-Agent' = 'oh-my-mimo-zsh' } -TimeoutSec 30
                if ($api) { break }
            } catch { continue }
        }
        if (-not $api) { $api = Invoke-RestMethod -Uri 'https://api.github.com/repos/starship/starship/releases/latest' `
                        -Headers @{ 'User-Agent' = 'oh-my-mimo-zsh' } -TimeoutSec 30 }

        $tag  = $api.tag_name
        $asset = $api.assets | Where-Object { $_.name -match 'x86_64-pc-windows-msvc\.zip$' } | Select-Object -First 1
        if (-not $asset) { $asset = $api.assets | Where-Object { $_.name -match 'windows-msvc' } | Select-Object -First 1 }
        if (-not $asset) { throw '未找到 windows-msvc 资产' }

        foreach ($p in $Proxies) {
            $url = "${p}$($asset.browser_download_url)"
            Write-Log "下载 starship: $url"
            $zip = Join-Path $tmp 'starship.zip'
            try {
                if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
                    & curl.exe -fL --retry 2 --connect-timeout 20 --max-time 900 -o $zip $url 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "curl exit $LASTEXITCODE" }
                } else {
                    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 900
                }
                Expand-Archive -Path $zip -DestinationPath $tmp -Force
                $exe = Get-ChildItem -Path $tmp -Recurse -Filter 'starship.exe' | Select-Object -First 1
                if (-not $exe) { throw '压缩包内无 starship.exe' }
                Copy-Item $exe.FullName (Join-Path $dest 'starship.exe') -Force
                $env:PATH = "$dest;$env:PATH"
                Write-Ok "starship 安装完成 ($tag) -> $dest\starship.exe"
                return $true
            } catch {
                Write-Warn "该代理失败: $($_.Exception.Message)"
            }
        }
    } catch {
        Write-Warn "官方包安装失败: $($_.Exception.Message)"
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    return $false
}

# ---------------------------------------------------------------- 字体
function Install-Font {
    $dest = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null

    # 幂等：已注册则跳过
    $regPath = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
    $reg = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
    if ($reg -and ($reg.PSObject.Properties.Name -contains 'JetBrainsMonoNL Nerd Font Mono (TrueType)')) {
        Write-Ok '字体已注册（JetBrainsMonoNL Nerd Font Mono），跳过下载'
        return $true
    }

    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("nerd-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        foreach ($p in $Proxies) {
            foreach ($a in $NfAssets) {
                foreach ($v in $NfVersions) {
                    $url = "${p}https://github.com/ryanoasis/nerd-fonts/releases/download/$v/$a"
                    $zip = Join-Path $tmp "$v-$a.zip"
                    Write-Log "尝试下载字体: $url"
                    try {
                        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
                            & curl.exe -fL --retry 2 --connect-timeout 20 --max-time 2400 -C - -o $zip $url 2>&1 | Out-Null
                            if ($LASTEXITCODE -ne 0) { throw "curl exit $LASTEXITCODE" }
                        } else {
                            Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 2400
                        }
                        $ex = Join-Path $tmp 'x'
                        Expand-Archive -Path $zip -DestinationPath $ex -Force
                        $ttfs = Get-ChildItem -Path $ex -Recurse -Filter 'JetBrainsMonoNLNerdFontMono-*.ttf'
                        if (-not $ttfs) { throw '压缩包内无 JetBrainsMonoNLNerdFontMono-*.ttf' }
                        foreach ($t in $ttfs) {
                            Copy-Item $t.FullName (Join-Path $dest $t.Name) -Force
                            # 注册到当前用户字体
                            $regName = 'JetBrainsMonoNL Nerd Font Mono (TrueType)'
                            New-ItemProperty -Path $regPath -Name $regName -Value $t.FullName `
                                              -PropertyType String -Force | Out-Null
                        }
                        # 通知系统字体已变化
                        if (-not ('OmmFontBroadcast' -as [type])) {
                            Add-Type @"
using System;
using System.Runtime.InteropServices;
public class OmmFontBroadcast {
  [DllImport("gdi32.dll")] public static extern int AddFontResource(string lpszFilename);
  [DllImport("user32.dll")] public static extern int SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam,
      IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
}
"@
                        }
                        foreach ($t in $ttfs) { [OmmFontBroadcast]::AddFontResource($t.FullName) | Out-Null }
                        $r = [UIntPtr]::Zero
                        [OmmFontBroadcast]::SendMessageTimeout([IntPtr]0xffff, 0x001D, [UIntPtr]::Zero,
                            [IntPtr]::Zero, 2, 1000, [ref]$r) | Out-Null
                        Write-Ok "字体安装完成（$v/$a，$($ttfs.Count) 个字面）-> $dest"
                        return $true
                    } catch {
                        Remove-Item $zip -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Err '字体下载失败'
    return $false
}

# ---------------------------------------------------------------- 配置文件
function Install-Config {
    $cfg = Join-Path $env:USERPROFILE '.config'
    $sc  = Join-Path $cfg 'starship'
    New-Item -ItemType Directory -Force -Path $sc | Out-Null

    # 图标回填：files/demo.starship 是基准，防止 toml 里的 nerd font 私用区码位被清空。
    # files/starship-win.toml 已内联补全；这里额外做一次幂等校验（需要 python）。
    $patcher = Join-Path $ScriptDir 'patch-symbols.py'
    if (Test-Path $patcher) {
        $py = Get-Command python -ErrorAction SilentlyContinue
        if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
        if ($py) {
            & $py.Source $patcher (Join-Path $FilesDir 'starship-win.toml') | Out-Null
        } else {
            Write-Warn '未找到 python，跳过图标回填校验（toml 已内联补全）'
        }
    }

    # ---- 标语脚本：必须以 UTF-8 + BOM 落盘（PS 5.1 才会按 UTF-8 解析）----
    $sloganSrc = Join-Path $FilesDir 'random-slogan.ps1'
    $sloganDst = Join-Path $sc 'random-slogan.ps1'
    if (Test-Path $sloganSrc) {
        Copy-Utf8WithBom $sloganSrc $sloganDst
        Write-Ok "已安装 $sloganDst（UTF-8 + BOM）"
    } else {
        Write-Err "缺少 $sloganSrc，标语模块将不可用"
    }

    # ---- toml：替换占位符后以 UTF-8（无 BOM）落盘 ----
    #   __SLOGAN_SCRIPT__ : 标语脚本绝对路径（不含 shell 变量，cmd 回退也能用）
    #   __POWERSHELL__    : 本机可用的 PowerShell（pwsh 优先，冷启动更快；否则 powershell）
    $psShell = 'powershell'
    if (Get-Command pwsh -ErrorAction SilentlyContinue) { $psShell = 'pwsh' }
    $sloganPath = $sloganDst
    $tomlSrc = Join-Path $FilesDir 'starship-win.toml'
    $tomlDst = Join-Path $cfg 'starship.toml'
    $toml = Read-Utf8Text $tomlSrc
    $toml = $toml.Replace('__SLOGAN_SCRIPT__', $sloganPath).Replace('__POWERSHELL__', $psShell)
    if ($toml -match '__SLOGAN_SCRIPT__|__POWERSHELL__') {
        Write-Warn 'toml 中仍有未替换的占位符'
    }
    Write-Utf8Text $tomlDst $toml $false
    Write-Ok "已安装 $tomlDst（UTF-8 无 BOM，shell=$psShell）"
    Write-Host "    标语命令: & `"$sloganPath`"" -ForegroundColor DarkGray

    # zsh（若装了 MSYS2/Cygwin 等）才写 zshrc
    $zsh = Get-Command zsh -ErrorAction SilentlyContinue
    if ($zsh) {
        Copy-Item (Join-Path $FilesDir 'random-slogan.zsh') (Join-Path $sc 'random-slogan.sh') -Force
        Copy-Item (Join-Path $FilesDir 'zshrc') (Join-Path $env:USERPROFILE '.zshrc') -Force
        Write-Ok "已安装 $env:USERPROFILE\.zshrc 与 random-slogan.sh"
    } else {
        Write-Warn '未检测到 zsh，跳过 .zshrc（PowerShell 侧已可用）'
    }

    # PowerShell profile（PS 5.1 与 PS7 各一份）
    $block = Read-Utf8Text (Join-Path $FilesDir 'profile.ps1')
    $targets = @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
    )
    foreach ($t in $targets) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $t) | Out-Null
        if (Test-Path $t) {
            Copy-Item $t "$t.bak.$TS" -Force
            $cur = Read-Utf8Text $t
            if ($cur -notmatch 'starship init powershell') {
                Append-ToFile $t "`n$block"
                Write-Ok "已追加 starship 初始化 -> $t（原文件备份为 $t.bak.$TS）"
            } else {
                Write-Ok "已存在 starship 初始化，跳过 -> $t"
            }
        } else {
            Write-Utf8Text $t $block $true
            Write-Ok "已创建 $t"
        }
    }
}

# ---------------------------------------------------------------- Windows Terminal
function Set-TerminalDefault {
    if ($NoTerminal) { Write-Warn '已跳过 Windows Terminal 默认配置'; return }
    $settings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
    if (-not (Test-Path $settings)) {
        $settings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'
    }
    if (-not (Test-Path $settings)) { Write-Warn '未找到 Windows Terminal settings.json，跳过'; return }
    try {
        Copy-Item $settings "$settings.bak.$TS" -Force
        $raw = Get-Content $settings -Raw
        # 找到 PowerShell 的 profile GUID（Windows 内置：{61c54bbd-c2c6-5271-96e7-009a87ff44bf}）
        $guid = '{61c54bbd-c2c6-5271-96e7-009a87ff44bf}'
        if ($raw -match '"defaultProfile"\s*:\s*"\{?[0-9a-fA-F\-]{36}\}?"') {
            $new = [regex]::Replace($raw, '"defaultProfile"\s*:\s*"\{?[0-9a-fA-F\-]{36}\}?"', "`"defaultProfile`": `"$guid`"")
            Set-Content -Path $settings -Value $new -Encoding UTF8
            Write-Ok "Windows Terminal 默认配置已切到 PowerShell（备份 $settings.bak.$TS）"
        } else {
            Write-Warn 'settings.json 中未找到 defaultProfile，跳过'
        }
    } catch {
        Write-Warn "Windows Terminal 配置修改失败: $($_.Exception.Message)"
    }
}

# ---------------------------------------------------------------- main
Write-Log '开始安装（Windows 分支）'
if (-not (Install-Starship)) { Write-Warn 'starship 安装未成功，后续步骤可能失败' }
if (-not $NoFont)      { if (-not (Install-Font)) { Write-Warn '字体安装未成功' } }
Install-Config
Set-TerminalDefault

if (-not $NoVerify -and (Test-Path (Join-Path $ScriptDir 'verify.ps1'))) {
    Write-Host ''
    & (Join-Path $ScriptDir 'verify.ps1')
}

Write-Host ''
Write-Log '完成。重新打开 PowerShell / Windows Terminal 生效。'
