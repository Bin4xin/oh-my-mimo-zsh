# oh-my-mimo-zsh

zsh + [starship](https://starship.rs) + **JetBrainsMonoNL Nerd Font Mono** 的一键部署包（Sentinel 风格树形提示符）。

本目录是「配置源」：所有会落到用户主目录的文件都存放在 `files/`，由 `install.sh` 负责复制、安装依赖、换字体、切换默认 shell，`verify.sh` 负责出报告。

```
.
├── install.sh          # Linux/macOS 一键安装（非交互，全程无 y/N 提问）
├── verify.sh           # Linux/macOS 5 步核心验证 + 4 项附加检查
├── install.ps1         # Windows 一键安装（PowerShell 5.1+ / 7.x）
├── verify.ps1          # Windows 验证（5 步核心 + 附加检查）
├── PROMPT.md           # 可复用提示词（下次直接粘贴 / 调用）
├── README.md           # 使用说明、镜像策略、已知坑、上游出处
├── patch-symbols.py    # 按 demo.starship 回填被清空的 Nerd Font 图标（幂等）
├── files/              # 会被安装到 ~/.config 与 ~ 的最终生效文件
│   ├── starship.toml           → ~/.config/starship.toml          (Linux)
│   ├── starship-win.toml       → ~/.config/starship.toml          (Windows)
│   ├── demo.starship           # 图标基准（参照用，不安装）
│   ├── random-slogan.zsh       → ~/.config/starship/random-slogan.zsh (+ .sh 兼容名)
│   ├── random-slogan.ps1       → ~/.config\starship\random-slogan.ps1
│   ├── zshrc                   → ~/.zshrc
│   ├── profile.ps1             → $PROFILE (Windows PowerShell 5.1 与 PowerShell 7)
│   └── vendor/                 # 仓库自带资产（本地优先，零下载，见 MANIFEST.md）
│       ├── starship/starship-x86_64-unknown-linux-musl.tar.gz  # v1.28.0（官方 tarball）
│       ├── fonts/JetBrainsMonoNLNerdFontMono-*.ttf ×16         # nerd-fonts v3.5.1
│       ├── SHA256SUMS          # 完整性基线（sha256sum -c）
│       └── MANIFEST.md         # 来源 / 许可 / 升级流程
└── reference/          # 上游原始文件，仅供比对
    ├── upstream-starship.toml
    ├── upstream-starship-win.toml
    ├── upstream-random-slogan.sh
    └── upstream-zshrc
```

## 快速开始

```bash
cd /home/bin4xin/aiWorkspace/oh-my-mimo-zsh
./install.sh          # 安装（Ubuntu / macOS 均可，普通用户裸跑即可）
./verify.sh           # 验证（可反复执行）
```

可选参数：

| 参数 | 作用 |
|---|---|
| `--user <name>` | 用户级组件装到 `<name>` 家目录（Linux 用 getent、macOS 用 dscl 解析）；目标 = `--user` > `SUDO_USER` > 执行身份 |
| `--no-verify` | 安装后不自动跑验证 |
| `--keep-zshrc` | 保留原有 `~/.zshrc` 内容，只在末尾追加（默认会备份并覆盖） |
| `--no-shell` | 不改默认 shell |

安装完成后执行 `exec zsh`（或重新登录）生效。

平台差异：macOS 跳过 apt 源与 chsh（默认 shell 即 zsh），**全流程无需 sudo**（无系统级步骤）；
starship 直下官方 `*-apple-darwin` tarball（不依赖 Homebrew，按 `uname -m` 选 x86_64/arm64，
x86_64 版 minOS 10.12 → Catalina 可用）、字体拷入 `~/Library/Fonts`（绝不清理该目录下已有其它字体）；
登录横幅 `motd-notice` 仅 Linux。

## 安装流程与镜像策略

1. **平台识别**：`uname` → 只跑 `linux`/`macos` 对应分支；Ubuntu 走 apt 分支。
2. **apt 源**：自动改写为清华 TUNA `https://mirrors.tuna.tsinghua.edu.cn/ubuntu/`
   （改前备份 `ubuntu.sources.bak.<时间戳>`；重复 scheme 的坏行会被**自愈**）。
   改写后三道校验——写盘无双 scheme、`apt-get update` 成功（退出码 + 输出中无
   指向镜像的 `Err:` 行）、`zsh` 有安装候选——任一不过即回滚原始源重试并报告；
   回滚后仍不可用则**终止安装**（zsh 装不上同样终止，不带病继续）。
3. **依赖**：`apt-get install -y --no-install-recommends zsh git curl unzip fontconfig python3`，
   另装 `zsh-autosuggestions`（apt 优先，失败则按代理顺序 `git clone` 到 `~/.zsh/zsh-autosuggestions`）。
4. **starship**：**本地优先** —— 用仓库自带 `files/vendor/starship/` 的官方 tarball
   （v1.28.0，对 `SHA256SUMS` 校验，零网络）；版本被 `STARSHIP_VERSION` 覆盖或
   vendor 文件缺失/损坏时回退网络：按代理顺序下载官方 tarball + 官方 `.sha256` 校验
   （失败显式终止），装到 `~/.local/bin/starship`。
5. **字体**：**本地优先** —— 用仓库自带 `files/vendor/fonts/` 的 16 个字重
   （nerd-fonts v3.5.1，逐文件对 `SHA256SUMS` 校验，零网络），拷入
   `~/.local/share/fonts` 后 `fc-cache -f`（字族名 `JetBrainsMonoNL Nerd Font Mono`）；
   任一文件缺失/损坏则清场回退网络：jsdelivr CDN 直取单个 TTF → 官方 zip 经代理回退。
6. **配置**：按上表复制到 `~/.config` 与 `~`。
7. **默认 shell**：`chsh` 遇 `PAM: Authentication failure` 时改用 `sudo chsh -s /usr/bin/zsh $USER`。

**GitHub 代理回退顺序**（脚本内 `PROXIES` 数组，可自行调整）：

| 代理 | 实测结果（2026-12） |
|---|---|
| `https://gh-proxy.com/` | 最稳，实测首选（install.sh 默认第一顺位） |
| `https://ghfast.top/` | 部分网络 DNS 不可解析（秒失败但无害，仍留在回退链） |
| `https://ghproxy.net/` | 偶发 502 / 403，不稳定 |
| 直连 github.com | 最后兜底；部分网络连接被重置 |

## Windows 分支

```powershell
cd <本目录>
powershell -ExecutionPolicy Bypass -File .\install.ps1   # 或 pwsh
powershell -ExecutionPolicy Bypass -File .\verify.ps1
```

`install.ps1` 做的事（全程非交互）：

1. **starship**：`winget --id Starship.Starship --silent --disable-interactivity --accept-source-agreements --accept-package-agreements`
   → `scoop install starship` → `choco install starship -y`
   → 官方预编译包（GitHub API 取 `x86_64-pc-windows-msvc.zip`，按代理顺序下载），装到 `%USERPROFILE%\.local\bin\starship.exe`。
2. **字体**：按 `代理 × 资产 × 版本` 矩阵下载 nerd-fonts 压缩包 → 只取
   `JetBrainsMonoNLNerdFontMono-*.ttf` → 复制到 `%LOCALAPPDATA%\Microsoft\Windows\Fonts`
   → 注册到 `HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts`
   → `AddFontResource` + `WM_FONTCHANGE` 广播，即装即生效、无需重启。
3. **配置**：`%USERPROFILE%\.config\starship.toml`（用 `starship-win.toml`，安装时替换
   `__SLOGAN_SCRIPT__` / `__POWERSHELL__` 两个占位符）、
   `%USERPROFILE%\.config\starship\random-slogan.ps1`（强制写成 **UTF-8 + BOM**）；
   若检测到 zsh（MSYS2/Cygwin）再写 `.zshrc` 与 `random-slogan.sh`；
   PowerShell profile（PS 5.1 与 PS7 各一份）写入 PATH、`STARSHIP_CONFIG` 与
   `Invoke-Expression (&starship init powershell)`，已有内容先备份。
4. **Windows Terminal**：改 `settings.json` 的 `defaultProfile` 指向内置 PowerShell
   （GUID `{61c54bbd-c2c6-5271-96e7-009a87ff44bf}`），改前备份。

参数：`-NoVerify`、`-NoFont`、`-NoTerminal`。

Windows 版与 Linux 版的差异：

| 项 | Linux | Windows |
|---|---|---|
| 主配置 | `files/starship.toml` | `files/starship-win.toml`（battery → memory_usage） |
| 标语脚本 | `random-slogan.zsh`（zsh） | `random-slogan.ps1`（PowerShell，同一批 41 条文本） |
| 自定义模块 shell | `shell = ["zsh"]` | `shell = ["<pwsh\|powershell>", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command"]` + `use_stdin = false` + 绝对路径 |
| 文件编码 | UTF-8 | `.ps1` = **UTF-8 + BOM**，`.toml` = UTF-8 无 BOM |
| 字体安装 | `~/.local/share/fonts` + `fc-cache` | `%LOCALAPPDATA%\Microsoft\Windows\Fonts` + 注册表 + `WM_FONTCHANGE` |
| 默认 shell | `sudo chsh -s /usr/bin/zsh` | Windows Terminal `defaultProfile` |

> PowerShell 里 `''` 是转义撇号，所以 Windows 版标语会正常显示 `you're`；
> zsh 里 `''` 是「闭合再开启引号」，Linux 版会显示成 `youre`（上游脚本原生行为，未改）。

### Windows 标语模块排障（custom.random_slogan 显示空白）

**现象**：`starship explain` 里 custom 段是 `"  "`（两个空格），提示符上标语位置什么都没有。

**根因**（已用 starship 1.28.0 源码 + 本机 pwsh 复现定位）：custom 模块的 `command`
执行失败、stdout 为空、或超时，**三种情况渲染结果完全一样，都是两个空格**。
原配置同时踩了三个坑：

| 坑 | 说明 | 修法 |
|---|---|---|
| 嵌套 PowerShell | `command = "powershell ... -File x.ps1"` + `shell=["powershell","-NoProfile","-Command"]` = 两次进程冷启动（>600ms），撞上 starship 默认 `command_timeout=500ms` → 超时 → 输出被丢弃 | 改成**单层调用**：`command = '& "绝对路径"'`，脚本在同一个 PowerShell 进程内跑，只冷启动一次 |
| 命令里带 shell 变量 | `$env:USERPROFILE` 只在 PowerShell 里会展开。一旦 starship 找不到 `powershell.exe` 而回退到 `cmd /C`，`$env:USERPROFILE` 就是字面量 → 脚本路径不存在 → 退出码非 0 → stdout 为空 | 命令里**不放任何 shell 变量**，路径由 `install.ps1` 在安装时写死成绝对路径 |
| `.ps1` 编码 | Windows PowerShell 5.1 读取**无 BOM** 的 `.ps1` 时按系统 ANSI 码页解码（中文系统 = GBK），中文注释与 emoji 全部乱码；stdout 重定向时又按 ANSI 码页输出，emoji 被替换成 `?` | `.ps1` 强制存成 **UTF-8 + BOM**；脚本内检测到 stdout 被重定向时把 `[Console]::OutputEncoding` 切成 UTF-8 |

**当前配置**（`files/starship-win.toml`，`install.ps1` 安装时替换两个占位符）：

```toml
command_timeout = 2000        # 根级：Windows 上 PowerShell 冷启动 300-500ms，默认 500ms 会误杀

[custom.random_slogan]
command = '& "__SLOGAN_SCRIPT__"'          # → & "C:\Users\<你>\.config\starship\random-slogan.ps1"
shell  = ["__POWERSHELL__", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command"]
use_stdin = false
```

- `__SLOGAN_SCRIPT__` → 标语脚本绝对路径（`install.ps1` 写入）
- `__POWERSHELL__` → `pwsh`（有就用，冷启动更快）或 `powershell`
- 手动改配置时把 `command` 写成 `& "$env:USERPROFILE\.config\starship\random-slogan.ps1"` 也行，
  但**不要**再套一层 `powershell -File`。
- `verify.ps1` 的「附加 D」会直接检查真实提示符里有没有 `•`，作为这个故障的回归测试。

**排查命令**：

```powershell
# 1) 看 custom 段解析成什么
starship print-config | Select-String -Pattern 'custom' -Context 0,6
# 2) 手工跑一遍命令，stdout 必须非空、退出码必须为 0
& "$env:USERPROFILE\.config\starship\random-slogan.ps1"
# 3) 带日志看 starship 侧的判断
$env:STARSHIP_LOG='debug'; starship explain
```

## 验证

`verify.sh` 会打印每一步的真实命令与真实输出，并给出 PASS/FAIL 计数（共 11 项断言：5 步核心 + 6 项附加）：

1. `zsh --version`
2. `starship --version`
3. `fc-list` / `fc-match` 确认 `JetBrainsMonoNL Nerd Font Mono`（16 个字面）
4. `zsh -i -c 'echo "$STARSHIP_CONFIG"'`
5. 直接执行 `~/.config/starship/random-slogan.zsh`
6. 附加：`starship print-config` 解析、`getent passwd` 默认 shell、pty 渲染提示符、
   `HISTFILE/HISTSIZE/SAVEHIST` 与 `zsh-autosuggestions` 是否加载

`verify.ps1` 对应 5 步核心 + 4 项附加（A 配置可解析 / B profile / C 提示符渲染 /
**D 标语模块渲染**）。附加 D 是「标语空白」故障的回归检查：直接看真实提示符里有没有 `•`。

## zsh history 与 autosuggestions

`files/zshrc` 里带一段带标记的块（`# >>> oh-my-mimo-zsh: history + autosuggestions >>>`），
重复安装时会被整块替换，不会叠加：

| 项 | 值 |
|---|---|
| `HISTFILE` | `~/.zsh_history`（权限 600） |
| `HISTSIZE` / `SAVEHIST` | 50000 / 50000 |
| `setopt` | `SHARE_HISTORY` `HIST_IGNORE_ALL_DUPS` `HIST_IGNORE_SPACE` `HIST_REDUCE_BLANKS` `HIST_VERIFY` `HIST_FCNTL_LOCK` |
| 插件加载 | 依次探测 `/usr/share/zsh-autosuggestions/` → `/usr/share/zsh/plugins/...` → `~/.zsh/zsh-autosuggestions/`，命中即 `source` |

`SHARE_HISTORY` 会同时打开 `EXTENDED_HISTORY`，历史文件里带时间戳（`fc -l` 仍可正常读）。
zsh 的 `-c` 一次性 shell **不会**加载历史文件，所以验证历史请用真实交互终端（或 `pty`）。

## 提示符效果

```
╭──░░░▒█   󰕈 bin4xin     🐏 1GiB/15GiB   @192.168.142.128  ·
├──░░░▒█▀▀░░░░█▀▀░░░░█▀█░░░░▀█▀░░░░▀█▀░░░░█▀█░░░░█▀▀░░░░█░░░░░░▀█▀░░
├──░░░▒▀▀█░░░░█▀▀░░░░█░█░░░░░█░░░░░░█░░░░░█░█░░░░█▀▀░░░░█░░░░░░░█░░░
├──░░░▒▀▀▀░▀░░▀▀▀░▀░░▀░▀░░░░▀░░░▀░░▀▀▀░▀░░▀░▀░░░░▀░░░░░░░░░░░░░░░░░░░░░░
├──░░░▒█ gitrepo  • 🌿 So here's the thing, my girlfriend... •   master  ·
╰─>░░░▒█<Bin4xin@Sentinel, Lab Terminal> [❯❯❯]
```

随机标语位于 `$directory` 与 `$git_branch` 之间，配色为 macintosh 调色板
（red / green / peach / lavender / yellow / rosepink）。

## 上游出处

配置原型来自作者仓库 <https://github.com/Bin4xin/bigger-than-bigger/tree/master/assets/oh-my-zsh>
（`starship.toml`、`starship - win.toml`、`zshrc`、`random-slogan.sh`），原始文件已备份在 `reference/`。

本仓库在 upstream 基础上做了这些**必要修正**（starship 格式语法层面）：

| 位置 | 修正 |
|---|---|
| `[character]` | `$$` 不是合法转义 → 改为 `[\[❯❯❯\]](bold fg:green bg:rainbowpink)` / `[\[❮❮❮\]](...)` |
| 主 `format` | `$custom.random_slogan` → `${custom.random_slogan}`（必须是独立片段，不能放进 `[...]`） |
| `[python]` | `($$#virtualenv\)$$)` → `(\(#$virtualenv\))`（渲染成 `(#.venv)`） |
| `[custom.*]` | `shell = ["zsh","-c"]` → `shell = ["zsh"]`（starship 把命令写进 shell 的 stdin，`zsh -c` 会输出为空） |
| `[custom.random_slogan]`（Windows） | 去掉嵌套 `powershell -File`、去掉 `$env:` 变量、脚本路径写死为绝对路径、`command_timeout` 提到 2000ms（详见上文排障表） |
| `.ps1` 文件编码 | 全部改成 UTF-8 + BOM，并让脚本在 stdout 重定向时输出 UTF-8（PS 5.1 否则会按 GBK 解码/输出） |
| `[os.symbols]` | 码位对齐上游：`CentOS U+0F304`、`Redhat/RedHatEnterprise U+F111B` 等，全部经 fontTools cmap 校验存在于目标字体 |
| `[git_branch]` 等 12 个模块的 `symbol` | 按 `files/demo.starship` 回填被清空的 Nerd Font 图标（见下表） |
| `[time]` | `format` 里补回时钟图标 `U+F43A`（`oct-clock`） |
| 字体目录 | 只保留 `JetBrainsMonoNL Nerd Font Mono` 单一字族 |

### 回填的 Nerd Font 图标

`files/demo.starship` 是图标基准。上游文件在传输/编辑过程中把私用区码位丢成了空字符串，
导致 `git_branch`、`python`、`rust` 等模块只显示文字没有图标。已按 demo 逐项补回：

| 段 | 码位 | Nerd Font 名称 |
|---|---|---|
| `[git_branch]` | `U+F418` | `oct-git_branch` |
| `[nodejs]` | `U+E718` | `dev-nodejs_small` |
| `[c]` | `U+E61E` + 空格 | `custom-c` |
| `[rust]` | `U+E7A8` | `dev-rust` |
| `[golang]` | `U+E627` | `seti-go` |
| `[php]` | `U+E608` | `seti-php` |
| `[kotlin]` | `U+E634` | `seti-kotlin` |
| `[haskell]` | `U+E61F` | `seti-haskell` |
| `[python]` | `U+E606` | `seti-python` |
| `[swift]` | `U+E755` | `dev-swift` |
| `[docker_context]` | `U+F308` | `linux-docker` |
| `[conda]` | `U+F10C` | `fa-circle_o` |
| `[time]`（format 内） | `U+F43A` | `oct-clock` |

全部码位均已用 fontTools 读 `JetBrainsMonoNLNerdFontMono-Regular.ttf` 的 cmap 核验存在。
重新回填用 `./patch-symbols.py`（幂等，按 section 精确定位，不会误伤其它 `symbol` 字段）。

> 标语脚本里的 `''` 在 zsh 中是「结束引号再开引号」，因此 `you're` 会渲染成 `youre`。
> 这是上游脚本的原生行为，按「标语文本原样不可改」的要求未做修改。
