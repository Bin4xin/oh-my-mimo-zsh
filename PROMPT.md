# 可复用提示词（直接复制给 AI Agent / 或自己下次调用）

> 本文件是「一次性装好 zsh + starship + JetBrainsMonoNL Nerd Font Mono」这件事的完整提示词。
> 下次直接粘贴下面代码块内容，或执行本仓库的 `./install.sh`。

---

## 提示词正文（复制这段）

```text
请在当前这台 Linux 机器上，完整配置一套 zsh + starship + JetBrainsMonoNL Nerd Font Mono 的终端环境，
全过程必须非交互（不得出现任何 y/N 提问），并在最后给出真实的验证命令与输出。

【0. 平台识别】
先自动识别平台，只执行匹配的那一条分支，不要把多个发行版的命令混着跑。
本机为 Ubuntu 26.04.1（Debian/Ubuntu 分支），有 sudo 且免密。

【1. 软件源与下载加速】
- apt 源改写为清华 TUNA：https://mirrors.tuna.tsinghua.edu.cn/ubuntu/
  （deb822 文件 /etc/apt/sources.list.d/ubuntu.sources，改前备份；
    改后校验：update 成功且无指向镜像的 Err 行、zsh 有安装候选；
    任一不过则回滚原始源并重试，报告回滚结果；仍不可用则终止，不继续）
- GitHub 资产按顺序尝试代理，前一个失败自动换下一个，并记录每个代理的结果：
    https://ghfast.top/  →  https://gh-proxy.com/  →  https://ghproxy.net/  →  直连
  （实测：直连 github.com 连接重置；ghproxy.net 500/403；ghfast.top 最快）

【2. 安装组件】
- apt -y 安装：zsh git curl unzip fontconfig
- starship：先看 apt 候选版本（Ubuntu 只有 1.22.1，太旧），
  因此用官方安装脚本，并把 base-url 指向代理前缀，例如：
  INSTALL_DIR=$HOME/.local/bin bash install.sh --yes \
    --base-url "https://ghfast.top/https://github.com/starship/starship/releases"
  最终应得到 starship 1.28.x 位于 ~/.local/bin/starship
- 字体： nerd-fonts 的 JetBrainsMonoNL.zip 这个资产在所有版本里都不存在（要说明这一点），
  改用 JetBrainsMono.zip（v3.5.1），它内部含 JetBrainsMonoNLNerdFontMono-*.ttf，
  即字族 "JetBrainsMonoNL Nerd Font Mono"（NL=无连字，Mono=等宽）。
  只安装该字族（16 个字面），装到 ~/.local/share/fonts/JetBrainsMonoNL/，然后 fc-cache -f。
  下载用 curl -C - 断点续传，因为文件约 134MB。

【3. 写配置文件】（全部用带引号的 heredoc <<'EOF'，让 \、\u0020、$symbol、$version、$(...) 原样落盘）
- ~/.config/starship/random-slogan.zsh   —— 标语脚本，文本原样不可改，chmod +x
- ~/.config/starship.toml                 —— 主配置；标语输出必须在 $git_branch 之前
- ~/.zshrc                                —— PATH(含 ~/.local/bin)、STARSHIP_CONFIG、eval "$(starship init zsh)"

【4. 切换默认 shell】
chsh 若报 "PAM: Authentication failure"，改用 sudo chsh -s /usr/bin/zsh $USER，并说明原因。

【5. 验证】（必须给出真实命令与真实输出，不接受“应该可以”）
1) zsh --version
2) starship --version
3) fc-list 确认存在 16 个 "JetBrainsMonoNL Nerd Font Mono" 字面
4) zsh -i -c 'echo "$STARSHIP_CONFIG"'  →  应为 ~/.config/starship.toml
5) 直接执行 random-slogan.zsh，确认输出 "• <标语> •"
附加：starship print-config 退出码 0 且无 WARN/ERROR；getent passwd 确认默认 shell；
用 python3 pty.fork() 起真实 pty 渲染提示符，确认标语位于 $directory 与 $git_branch 之间。

【6. 已知的坑（别再踩）】
- starship 格式串里 $$ 不是合法转义（会报 expected variable_name），写美元符要用 \$
- 自定义模块必须写成 ${custom.xxx}，写 $custom.xxx 会原样输出；而且 ${custom.xxx}
  只能作为独立片段，不能塞进 [...] 分组里
- 自定义模块 shell = ["zsh","-c"] 会输出为空（starship 把命令写进 shell 的 stdin，
  zsh -c 空命令串什么都不做）；要写 shell = ["zsh"]
- python 模块的虚拟环境写法：'[[ $symbol( $version)(\(#$virtualenv\)) ](fg:crust bg:green)]($style)'
- 字符模块： success_symbol = '[\[❯❯❯\]](bold fg:green bg:rainbowpink)'
              error_symbol   = '[\[❮❮❮\]](bold fg:rosepink bg:rainbowpink)'
- os.symbols 用的是 nerd-fonts 的 md-/linux- 系列码位，建议按官方上游配置对齐：
  CentOS U+0F304(linux-centos)、Redhat/RedHatEnterprise U+F111B(md-redhat)、
  Ubuntu U+F0548(md-ubuntu)、Debian U+F08DA(md-debian)

【7. 交付要求】
最后给出：改动清单、每条命令的真实输出、镜像回退实测结果，
以及所有与原始要求的偏差及偏差原因（字体资产回退、编码修复、chsh 的 PAM 绕过等）。
```

---

## Windows 版提示词（复制这段）

```text
请在当前这台 Windows 机器上，完整配置一套 starship + JetBrainsMonoNL Nerd Font Mono 的终端环境，
并把随机标语模块接上。全过程必须非交互（winget/scoop/choco 都要带静默与自动同意参数），
最后给出真实的验证命令与输出。

【0. 平台识别】
只走 Windows 分支，不要混用 Linux 的 apt / chsh 命令。

【1. starship 安装（按顺序回退）】
1) winget install --id Starship.Starship -e --silent --disable-interactivity
      --accept-source-agreements --accept-package-agreements
2) scoop install starship
3) choco install starship -y --no-progress
4) 官方预编译包：GitHub API 取最新 release 里名字匹配 x86_64-pc-windows-msvc.zip 的资产，
   按代理顺序下载并解压出 starship.exe，放到 %USERPROFILE%\.local\bin\
   代理顺序：https://ghfast.top/ → https://gh-proxy.com/ → https://ghproxy.net/ → 直连

【2. 字体】
- nerd-fonts 的 JetBrainsMonoNL.zip 资产在所有版本中都不存在，
  用 JetBrainsMono.zip（内含 JetBrainsMonoNLNerdFontMono-*.ttf）
- 只安装 JetBrainsMonoNL Nerd Font Mono 这一个字族（16 个字面）：
  复制到 %LOCALAPPDATA%\Microsoft\Windows\Fonts
  并在 HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts 注册
  "JetBrainsMonoNL Nerd Font Mono (TrueType)" → 字体文件全路径
  最后 AddFontResource + SendMessageTimeout 广播 WM_FONTCHANGE（0x001D），即时生效不用重启
- 下载用 curl.exe（Windows 10 1803+ 自带）并带 --retry，文件约 134MB

【3. 配置文件】
- %USERPROFILE%\.config\starship.toml      ← 用 Windows 版配置（battery 换成 memory_usage）
- %USERPROFILE%\.config\starship\random-slogan.ps1  ← 标语脚本（PowerShell 版）
  ⚠ 所有 .ps1 必须存成「UTF-8 + BOM」：Windows PowerShell 5.1 读取无 BOM 的 .ps1 时
    会按系统 ANSI 码页（中文系统=GBK）解码，中文注释和 emoji 全变乱码；
    stdout 被重定向时它又按 ANSI 码页输出，emoji 会被替换成 '?'，
    所以脚本里还要在 [Console]::IsOutputRedirected 时把 [Console]::OutputEncoding
    设成 [System.Text.UTF8Encoding]::new($false)。
  ⚠ .toml 相反：必须「UTF-8 无 BOM」，starship 的 TOML 解析器不认 BOM。
- PowerShell profile（Windows PowerShell 5.1 与 PowerShell 7 各一份）写入：
    $env:PATH 加入 %USERPROFILE%\.local\bin
    $env:STARSHIP_CONFIG = %USERPROFILE%\.config\starship.toml
    Invoke-Expression (&starship init powershell)
  已有 profile 先备份，已含 starship init 则不重复追加

【4. starship 配置里的坑（Windows 同样适用）】
- 字符模块： success_symbol = '[\[❯❯❯\]](bold fg:green bg:rainbowpink)'
              error_symbol   = '[\[❮❮❮\]](bold fg:rosepink bg:rainbowpink)'
- 标语模块必须写成 ${custom.random_slogan}（独立片段，不能放进 [...] 分组）
- 自定义模块在 Windows 上要显式写：
    shell = ["powershell", "-NoProfile", "-Command"]
    use_stdin = false
  否则 starship 把命令写进 shell 的 stdin，PowerShell 收不到
- ⚠ 标语模块「空白」的三大坑（custom 模块失败/超时/输出为空，渲染出来都是两个空格）：
  a) 不要嵌套 PowerShell。写成 command = "powershell ... -File x.ps1" 会冷启动两次（>600ms），
     撞上 starship 默认 command_timeout=500ms → 超时 → 输出被丢弃。
     正确写法是单层：command = '& "<绝对路径>"'，脚本在同一个 PowerShell 进程内跑。
  b) 命令里不要放 $env:USERPROFILE 这类 shell 变量。starship 找不到 powershell.exe 时会
     回退到 cmd /C，cmd 不认 $env:，脚本路径变字面量 → 找不到文件 → 退出码非 0 → stdout 为空。
     路径由安装脚本写死成绝对路径最稳。
  c) 根级加 command_timeout = 2000（Windows 上 PowerShell 冷启动 300-500ms，500ms 会误杀）。
- python 虚拟环境写法：'[[ $symbol( $version)(\(#$virtualenv\)) ](fg:crust bg:green)]($style)'
- os.symbols 码位：CentOS U+0F304、Redhat/RedHatEnterprise U+F111B、Ubuntu U+F0548、
  Debian U+F08DA、Windows U+0E70F（用 fontTools cmap 核验存在于目标字体）

【5. Windows Terminal】
把 settings.json 的 defaultProfile 指向内置 PowerShell
（GUID {61c54bbd-c2c6-5271-96e7-009a87ff44bf}），改前备份 settings.json。

【6. 验证】（给真实命令与真实输出）
1) starship --version
2) 字体：Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
   确认存在 JetBrainsMonoNL Nerd Font Mono (TrueType)，且字体目录里 16 个 TTF
3) $env:STARSHIP_CONFIG 指向有效文件
4) 执行 random-slogan.ps1，确认输出 "• <标语> •"，且文件头 3 字节是 EF BB BF
5) starship print-config 退出码 0 且无 WARN/ERROR
6) starship prompt powershell 渲染出 [❯❯❯]，且标语位于 $directory 与 $git_branch 之间
7) 回归检查：starship prompt 的输出里必须出现 "•"（标语模块空白的专用断言）；
   若为空，用 $env:STARSHIP_LOG='debug'; starship explain 看 custom 段的判定
```

---

## 一句话版（脚本已经封装好时用）

```bash
cd /home/bin4xin/aiWorkspace/oh-my-mimo-zsh && ./install.sh
```

安装后再单独验证：

```bash
./verify.sh
```

---

## 上游出处（配置原型）

- 原作者仓库：<https://github.com/Bin4xin/bigger-than-bigger/tree/master/assets/oh-my-zsh>
  - `starship.toml` / `starship - win.toml` / `zshrc` / `random-slogan.sh`
- 本仓库 `reference/` 下已备份这些原始文件，便于比对。
- 本仓库 `files/` 下是「最终生效版」（相对上游修正了 starship 格式语法 + 字族裁剪）。

| 项 | 上游 | 本仓库最终版 |
|---|---|---|
| 标语脚本名 | `random-slogan.sh` | `random-slogan.zsh`（同时保留 `.sh` 兼容名，内容一致） |
| 自定义模块名 | `[custom.helloworld]` | `[custom.random_slogan]` |
| 标语位置 | 第 1 行 `$custom[](teal)`（该写法在 starship 里不生效） | `$directory` 之后、`$git_branch` 之前 |
| 字符符号 | `[\[❯❯❯\]](...)` | 同上（已修正 spec 里损坏的 `$$`） |
| python 虚拟环境 | `(\(#$virtualenv\))` | 同上（已修正 spec 里损坏的 `($$#virtualenv\)$$)`） |
| 字体 | 上游未指定 | 裁剪为仅 `JetBrainsMonoNL Nerd Font Mono` |
