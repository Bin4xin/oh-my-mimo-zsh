#!/usr/bin/env bash
# ==============================================================================
#  ps-lint.sh —— 用 PowerShell 解析器校验本仓库的 .ps1 文件语法
#  需要 pwsh（PowerShell 7，Linux 版即可）。没有 pwsh 时给出提示并跳过。
#
#  安装 pwsh（Linux，示例）：
#      curl -fL -o pwsh.tar.gz \
#        "https://ghfast.top/https://github.com/PowerShell/PowerShell/releases/download/v7.7.0/powershell-7.7.0-linux-x64.tar.gz"
#      mkdir -p /tmp/pwsh && tar -xzf pwsh.tar.gz -C /tmp/pwsh && chmod +x /tmp/pwsh/pwsh
#      export PATH="/tmp/pwsh:$PATH"
# ==============================================================================
set -uo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PWSH="$(command -v pwsh || true)"
[ -z "$PWSH" ] && [ -x /tmp/pwsh/pwsh ] && PWSH=/tmp/pwsh/pwsh

if [ -z "$PWSH" ]; then
  echo "[!] 未找到 pwsh，跳过 PowerShell 语法校验。"
  echo "    Linux 上可下载：https://github.com/PowerShell/PowerShell/releases （linux-x64.tar.gz）"
  exit 0
fi

"$PWSH" -NoProfile -Command '
$files = @("install.ps1","verify.ps1","files/profile.ps1","files/random-slogan.ps1")
$bad = 0
foreach ($f in $files) {
    if (-not (Test-Path $f)) { Write-Host "[SKIP] $f 不存在"; continue }
    $tokens = $null; $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f).Path, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors -and $errors.Count -gt 0) {
        Write-Host ("[SYNTAX FAIL] {0}" -f $f)
        $errors | ForEach-Object { Write-Host ("    line {0}: {1}" -f $_.Extent.StartLineNumber, $_.Message) }
        $bad++
    } else {
        Write-Host ("[SYNTAX OK]   {0}" -f $f)
    }
}
Write-Host ""
Write-Host ("PowerShell 解析失败数: {0}" -f $bad)
if ($bad -gt 0) { exit 1 }
'
