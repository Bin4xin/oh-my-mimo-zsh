# ==============================================================================
#  oh-my-mimo-zsh —— PowerShell profile（Windows）
#  安装到 $PROFILE：
#    Windows PowerShell 5.1 : $HOME\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1
#    PowerShell 7           : $HOME\Documents\PowerShell\Microsoft.PowerShell_profile.ps1
#  install.ps1 会自动写入这两个位置（已存在则追加，不存在则创建）。
# ==============================================================================

# PATH：加入用户级安装目录（starship.exe 所在）
$extra = @(
    (Join-Path $env:USERPROFILE '.local\bin'),
    (Join-Path $env:USERPROFILE 'scoop\shims')
)
foreach ($p in $extra) {
    if ((Test-Path $p) -and ($env:PATH -notlike "*$p*")) {
        $env:PATH = "$p;$env:PATH"
    }
}

# starship 配置位置
$env:STARSHIP_CONFIG = Join-Path $env:USERPROFILE '.config\starship.toml'

# 初始化 starship
if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression (&starship init powershell)
} else {
    Write-Host '[oh-my-mimo-zsh] 未找到 starship，请先执行 install.ps1' -ForegroundColor Yellow
}
