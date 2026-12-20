#!/usr/bin/env bash
# ==============================================================================
#  oh-my-mimo-zsh —— zsh + starship + JetBrainsMonoNL Nerd Font Mono 一键部署
#  完全非交互（无任何 y/N 提问），apt 走清华 TUNA；starship / 字体**本地优先**
#  （仓库自带 files/vendor/ 资产，对 SHA256SUMS 校验，零网络），缺失/损坏或
#  非 x86_64 Linux 时回退网络：starship 直下官方 tarball + 官方 .sha256 校验
#  （失败显式终止），字体走 CDN/多级代理回退。
#
#  用法:
#     ./install.sh                 # 完整安装（默认）
#     ./install.sh --user <name>   # 用户级组件装到 <name> 家目录（getent 解析；
#                                  #   目标 = --user > SUDO_USER > 执行身份；
#                                  #   非 root 直接跑时系统级步骤自动 sudo 重入）
#     ./install.sh --no-verify     # 安装后不跑验证
#     ./install.sh --keep-zshrc    # 不覆盖已有 ~/.zshrc（改为追加）
#     ./install.sh --no-shell      # 不改默认 shell
#
#  环境变量:
#     STARSHIP_VERSION=v1.29.0     # 覆盖 starship 版本（默认钉 v1.28.0 = vendor 版本）
# ==============================================================================
set -euo pipefail

# ---------- set -u 兜底：容器/CI 中 USER、HOME 可能未绑定 ----------
# （历史缺陷：set_default_shell 引用 $USER 在 CI 中触发 "USER: unbound variable" 中断）
: "${USER:=$(id -un 2>/dev/null || printf 'root')}"
# 家目录兜底：Linux getent → macOS dscl（无 getent）→ /root
: "${HOME:=$(getent passwd "$USER" 2>/dev/null | cut -d: -f6 \
   || { command -v dscl >/dev/null 2>&1 \
        && dscl . -read "/Users/$USER" NFSHomeDirectory 2>/dev/null | awk '{print $2}'; })}"
: "${HOME:=/root}"
export USER HOME

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES_DIR="$SCRIPT_DIR/files"
# 仓库自带资产（见 files/vendor/MANIFEST.md：来源、版本、升级流程）
VEND_DIR="$FILES_DIR/vendor"
VEND_STARSHIP_VER="v1.28.0"   # vendor 内 starship 版本，与 MANIFEST.md 同步
TS="$(date +%Y%m%d-%H%M%S)"

# 让 starship/zsh 工具在当前进程立即可用
export PATH="$HOME/.local/bin:$PATH"

# GitHub 代理优先级：按国内实测重排 —— gh-proxy.com 最稳，ghfast.top 部分网络
# DNS 不可解析（秒失败但无害），ghproxy.net 偶发 502，直连 github 放最后兜底
PROXIES=("https://gh-proxy.com/" "https://ghfast.top/" "https://ghproxy.net/" "")
# nerd-fonts 版本回退顺序
NF_VERSIONS=("v3.5.1" "v3.2.1" "v3.0.2" "v2.3.3")
# 资产说明：官方文档写的是 JetBrainsMonoNL.zip，但该资产在所有版本中都不存在
#         （JetBrainsMono.zip 内含目标字族），故 zip 回退只取 JetBrainsMono.zip

RUN_VERIFY=1
KEEP_ZSHRC=0
CHANGE_SHELL=1
TARGET_USER=""
ORIG_ARGS="$*"
while [ $# -gt 0 ]; do
  case "$1" in
    --user)       [ $# -ge 2 ] || { echo "--user 需要用户名参数" >&2; exit 2; }; TARGET_USER="$2"; shift 2 ;;
    --user=*)     TARGET_USER="${1#--user=}"; shift ;;
    --no-verify)  RUN_VERIFY=0; shift ;;
    --keep-zshrc) KEEP_ZSHRC=1; shift ;;
    --no-shell)   CHANGE_SHELL=0; shift ;;
    -h|--help)    sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

# ---------- 输出helpers ----------
log()  { printf '\033[1;36m[oh-my-mimo-zsh]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✔\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m  ✘\033[0m %s\n' "$*"; }
die()  { err "$*"; exit 1; }

# 家目录解析：Linux 用 getent，macOS 无 getent 改用 dscl，最后 ~ 兜底
# （pipefail 注意：任何一环未命中都必须 || true，否则 errexit 静默退出）
user_home() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" 2>/dev/null | cut -d: -f6 || true
  elif command -v dscl >/dev/null 2>&1; then
    dscl . -read "/Users/$1" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true
  else
    eval "printf '%s\n' ~$1" 2>/dev/null || true
  fi
}

# sha256：macOS 只有 shasum，没有 sha256sum
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# ---------- sudo ----------
# 非 root：优先免密 sudo -n；交互终端可现场输密码；
# 非交互（或无 sudo）且无法免密 → 优雅 fatal 并提示 sudo $0（失败面用例 X）
# macOS 例外：全流程**没有系统级步骤**（无 apt/dnf/pacman，且跳过 chsh），
#   普通用户裸跑、以及 --user 指向**自己**时都只写自己家目录，不得因
#   「无法免密 sudo」而 fatal；只有 --user 指向**他人**（要写他人 HOME）才需要 root。
SUDO=""
if [ "$(id -u)" -ne 0 ] \
   && { [ "$(uname -s)" != "Darwin" ] \
        || { [ -n "$TARGET_USER" ] && [ "$TARGET_USER" != "$(id -un)" ]; }; }; then
  if sudo -n true 2>/dev/null; then
    SUDO="sudo -n"
  elif command -v sudo >/dev/null 2>&1 && [ -t 0 ]; then
    SUDO="sudo"   # 交互终端：sudo 可现场提示输密码
  else
    die "需要 root 权限但当前无法免密 sudo：请改用 sudo $0${ORIG_ARGS:+ $ORIG_ARGS}（或配置 NOPASSWD）"
  fi
fi

# ---------- 目标用户解析（--user > SUDO_USER > 执行身份，getent 校验） ----------
# 执行身份与目标解耦：root/sudo 跑时用户级组件装进目标用户家目录；
# 非 root 直接跑时目标 = 自己（系统级步骤已由上面的 $SUDO 前缀逐条重入）。
if [ -z "$TARGET_USER" ] && [ "$(id -u)" -eq 0 ] \
   && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
  TARGET_USER="$SUDO_USER"
fi
: "${TARGET_USER:=$USER}"
TARGET_HOME="$(user_home "$TARGET_USER")"
[ -n "$TARGET_HOME" ] && [ -d "$TARGET_HOME" ] \
  || die "目标用户不存在: ${TARGET_USER}（getent/dscl 无法解析其家目录）"
if [ "$TARGET_USER" != "$USER" ] || [ "$TARGET_HOME" != "$HOME" ]; then
  log "目标用户: ${TARGET_USER} → ${TARGET_HOME}（执行身份 $(id -un)）"
  USER="$TARGET_USER"
  HOME="$TARGET_HOME"
  export USER HOME XDG_DATA_HOME="$HOME/.local/share"
  export PATH="$HOME/.local/bin:$PATH"   # 目标用户的 starship 优先于任何残留
fi
need_root() {
  if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
    warn "需要 root 权限但当前无法免密 sudo，跳过：$*"
    return 1
  fi
  return 0
}

# ---------- 平台探测 ----------
detect_platform() {
  PLATFORM="unknown"; PKG="none"
  case "$(uname -s)" in
    Linux)
      PLATFORM="linux"
      if   command -v apt-get >/dev/null 2>&1; then PKG="apt"
      elif command -v dnf     >/dev/null 2>&1; then PKG="dnf"
      elif command -v pacman  >/dev/null 2>&1; then PKG="pacman"
      fi
      ;;
    Darwin)
      PLATFORM="macos"
      command -v brew >/dev/null 2>&1 && PKG="brew"
      ;;
  esac
  log "平台探测: $(uname -sr) → 分支=${PLATFORM} 包管理器=${PKG}"
}

# ---------- 1. apt 源 → 清华 TUNA ----------
# 事故记录（docs/error-ubuntu.md）：旧 sed 的替换串写成 "\1${mirror}"，而 mirror
# 自带 scheme，落盘就成了 `deb https://https://mirrors.tuna…/ubuntu/`，索引全取
# 失败；且 apt-get update 对「仓库失败但有旧索引」只警告、退出码仍为 0，回滚分支
# 没触发，安装一路带病继续 → verify FAIL=6。三道闸根治：
#   ① 写盘复检：残留双 scheme 即判写坏（同时 sed 已改为不重复 scheme、可自愈坏行）；
#   ② update 判据：退出码 + 输出中「指向本 mirror 主机的取失败行」（退出码会假阴性）；
#   ③ 索引可用性：zsh 必须有安装候选；任一不过 → 回滚备份 → 重验，仍不可用则失败。
apt_zsh_candidate_ok() {
  # apt-cache policy 的 Candidate 行为具体版本号才算可用；(none) = 索引没取到。
  # 不走管道：grep -q 提前退出会让 apt-cache 吃 SIGPIPE，set -o pipefail 下
  # 管道整体变 141，把「可用」误判成「不可用」（容器实测）；直接用 bash 正则匹配。
  local pol
  pol="$(apt-cache policy zsh 2>/dev/null)" || return 1
  [[ "$pol" =~ Candidate:[[:space:]]+[0-9] ]]
}

setup_apt_mirror() {
  local mirror="https://mirrors.tuna.tsinghua.edu.cn/ubuntu/"
  local backed=() pair reason=""

  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    local b="/etc/apt/sources.list.d/ubuntu.sources.bak.${TS}"
    $SUDO cp /etc/apt/sources.list.d/ubuntu.sources "$b" && backed+=("$b:/etc/apt/sources.list.d/ubuntu.sources")
    $SUDO sed -i -E "s|^URIs:.*|URIs: ${mirror}|" /etc/apt/sources.list.d/ubuntu.sources
  fi
  if [ -f /etc/apt/sources.list ]; then
    local b="/etc/apt/sources.list.bak.${TS}"
    $SUDO cp /etc/apt/sources.list "$b" && backed+=("$b:/etc/apt/sources.list")
    # 整段 URL 一次吃掉：可选的重复 scheme 组用于自愈 `https://https://…` 坏行；
    # 只认「主机名/ubuntu」边界（PPA 的 /owner/ppa/ubuntu、ubuntu-ports 不匹配，
    # 保持原样）；\2 = 行尾空白，原样保留。分隔符用 # —— 模式内有 | 且 mirror 含 /
    $SUDO sed -i -E "s#https?://([[:alpha:]][[:alnum:]+.-]*://)?[^/[:space:]]+/ubuntu/?([[:space:]]|\$)#${mirror}\\2#g" /etc/apt/sources.list
  fi

  # ── 校验 ①：写盘复检，残留双 scheme 即判写坏（防正则回归）──
  # 逐个存在的文件查：一次 grep 传两个路径时，缺的那个会把退出码顶成 2 掩盖真匹配
  local sf
  for sf in /etc/apt/sources.list /etc/apt/sources.list.d/ubuntu.sources; do
    [ -f "$sf" ] || continue
    if grep -qE '://[[:alpha:]][[:alnum:]+.-]*://' "$sf" 2>/dev/null; then
      reason="写入后残留重复 scheme（https://https://…）"
      break
    fi
  done

  # ── 校验 ②：update 三道判据 —— 退出码 / 输出中的取失败行 / 索引可用性 ──
  # 真机坑（容器实测）：镜像不可达但本地有旧索引时，apt-get update 只打
  # "Some index files failed… old ones used instead" 且退出码为 0，只看退出码
  # 会漏判；只扫输出又会被无关仓库的既有故障误伤，故按「失败行是否指向 TUNA」收口。
  if [ -z "$reason" ]; then
    local up_rc=0 up_tmp mirror_host="${mirror#*://}"
    mirror_host="${mirror_host%%/*}"   # 从 mirror 提取主机名（不写死，便于测试与换镜像）
    up_tmp="$(mktemp)"
    # tee 保留实时输出；pipefail 下管道退出码即 apt 的退出码，tee 不会吃掉它
    $SUDO apt-get update -y 2>&1 | tee "$up_tmp" || up_rc=$?
    if [ "$up_rc" -ne 0 ]; then
      reason="apt-get update 退出码非 0"
    elif awk -v mh="$mirror_host" '/^(Err:|E:)/ || /Failed to fetch/ {
                if (index($0, mh)) bad=1
              } END { exit !bad }' "$up_tmp"; then
      reason="${mirror_host} 取失败（见上方 Err/W 行）"
    fi
    rm -f "$up_tmp"
  fi
  if [ -z "$reason" ] && ! apt_zsh_candidate_ok; then
    reason="索引未取到（zsh 无安装候选）"
  fi
  if [ -z "$reason" ]; then
    ok "apt 源已切换到 TUNA: ${mirror}"
    return 0
  fi

  # ── 回滚：恢复改前备份 → 再 update → 再校验，全过才算回滚成功 ──
  if [ "${#backed[@]}" -gt 0 ]; then
    warn "TUNA 源不可用（${reason}），回滚原始源后重试"
    for pair in "${backed[@]}"; do
      $SUDO cp "${pair%%:*}" "${pair##*:}"
    done
    $SUDO apt-get update -y || { err "回滚后 apt-get update 仍失败"; return 1; }
    apt_zsh_candidate_ok || { err "回滚后 zsh 仍无安装候选：本机 apt 源不可用"; return 1; }
    warn "已回滚到原始 apt 源"
    return 0
  fi
  err "apt 源校验失败且无备份可回滚：${reason}"
  return 1
}

# ---------- 2. 依赖 ----------
# 关键依赖（zsh）装不上时必须让上层感知：历史缺陷是 apt 分支只 `&& ok`，
# 失败被吞、install 继续跑到 verify 才爆 6 个 FAIL（docs/error-ubuntu.md）
install_deps() {
  local rc=0
  case "$PKG" in
    apt)
      setup_apt_mirror || return 1
      if DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y --no-install-recommends \
        zsh git curl unzip fontconfig python3 ca-certificates >/dev/null; then
        ok "已安装: zsh git curl unzip fontconfig python3 ca-certificates"
      else
        warn "apt-get install 部分包失败（见上方 apt 输出）"
        rc=1
      fi
      ;;
    dnf)    $SUDO dnf install -y zsh git curl unzip fontconfig python3 ca-certificates >/dev/null && ok "已安装依赖(dnf)" || rc=1 ;;
    pacman) $SUDO pacman -S --noconfirm zsh git curl unzip fontconfig python3 ca-certificates >/dev/null && ok "已安装依赖(pacman)" || rc=1 ;;
    brew)
      # macOS：zsh 系统自带；starship/字体由各自步骤处理（brew 或 vendor/网络）
      if command -v zsh >/dev/null 2>&1; then
        ok "zsh 已存在（macOS 自带）：$(zsh --version 2>/dev/null | head -1)"
      elif brew install zsh; then
        ok "zsh 已通过 Homebrew 安装"
      else
        rc=1
      fi
      command -v git >/dev/null 2>&1 \
        || warn "git 缺失（zsh 插件克隆需要）：请执行 xcode-select --install"
      ;;
    none)
      warn "未检测到 Homebrew：zsh 用 macOS 自带版本，starship 走网络、字体走 vendor"
      ;;
    *)      warn "未识别的包管理器，仅安装 curl/unzip（若缺失）" ;;
  esac
  # 硬门禁：zsh 是整条链路的前提，缺失时绝不能“继续”
  if ! command -v zsh >/dev/null 2>&1; then
    err "关键依赖 zsh 未安装成功（包管理器=${PKG}）"
    return 1
  fi
  return "$rc"
}

# ---------- 3. starship ----------
# 上游官方 install.sh 在 bash（非 POSIX 模式）下会直接 exit 1（10ms 级失败），
# 且只认 BIN_DIR 不认 INSTALL_DIR；这里改为：直下官方 tarball + 官方 .sha256 校验。
starship_target() {
  local os arch
  os="$(uname -s)"; arch="$(uname -m)"
  case "$os" in
    Linux)
      case "$arch" in
        x86_64|amd64)  printf 'x86_64-unknown-linux-musl' ;;
        aarch64|arm64) printf 'aarch64-unknown-linux-musl' ;;
        armv7l|armv6l) printf 'arm-unknown-linux-musleabihf' ;;
        *) return 1 ;;
      esac ;;
    Darwin)
      case "$arch" in
        x86_64|amd64)  printf 'x86_64-apple-darwin' ;;
        aarch64|arm64) printf 'aarch64-apple-darwin' ;;
        *) return 1 ;;
      esac ;;
    *) return 1 ;;
  esac
}

install_starship() {
  if command -v starship >/dev/null 2>&1; then
    ok "starship 已存在: $(starship --version | head -1)  ($(command -v starship))"
    return 0
  fi
  local target
  if ! target="$(starship_target)"; then
    err "starship 不支持的平台/架构: $(uname -s)/$(uname -m)"
    return 1
  fi

  local ver="${STARSHIP_VERSION:-$VEND_STARSHIP_VER}" rel_path asset
  if [ "$ver" = "latest" ]; then
    rel_path="releases/latest/download"
  else
    rel_path="releases/download/${ver}"
  fi
  asset="starship-${target}.tar.gz"

  # 统一带模板：更严格的 mktemp 实现（老 BSD/Solaris 等）要求模板参数；
  # macOS 10.15 真机实测裸 `mktemp -d` 亦可用，带模板更稳且便于定位残留目录
  local tmp; tmp="$(mktemp -d "${TMPDIR:-/tmp}/omm-star.XXXXXX")" \
    || { err "无法创建临时目录（mktemp -d 失败）"; return 1; }
  local tgz="" sums="" expected="" actual="" got=0 p base

  # ----- 本地优先：仓库自带 vendor 资产（仅当目标版本 = vendor 钉扎版本）-----
  local vend="$VEND_DIR/starship/$asset"
  if [ "$ver" = "$VEND_STARSHIP_VER" ] && [ -f "$vend" ]; then
    actual="$(sha256_of "$vend" | awk '{print $1}')"
    if grep -qF "$actual" "$VEND_DIR/SHA256SUMS" 2>/dev/null; then
      ok "starship sha256 校验通过: ${actual}（本地 vendor，零下载）"
      tgz="$vend"
    else
      warn "本地 vendor starship 哈希不在 SHA256SUMS 中（疑似损坏），回退网络下载"
    fi
  fi

  # ----- 网络回退：直下官方 tarball + 官方 .sha256 校验 -----
  if [ -z "$tgz" ]; then
    tgz="$tmp/$asset"; sums="$tmp/$asset.sha256"
    for p in "${PROXIES[@]}"; do
      base="${p}https://github.com/starship/starship/${rel_path}"
      log "尝试下载 starship: ${base}/${asset}"
      if curl -fsSL --connect-timeout 8 --max-time 180 -o "$tgz" "${base}/${asset}" \
         && curl -fsSL --connect-timeout 8 --max-time 60 -o "$sums" "${base}/${asset}.sha256"; then
        got=1; break
      fi
      rm -f "$tgz" "$sums"
    done
    if [ "$got" != 1 ]; then
      err "starship 下载失败：所有源均不可用（gh-proxy/ghfast/ghproxy.net/直连）"
      rm -rf "$tmp"
      return 1
    fi

    # 官方 .sha256 校验（容忍 "hash" 或 "hash  filename" 两种格式）
    expected="$(head -1 "$sums" | awk '{print $1}' | tr -d '\r')"
    if ! printf '%s' "$expected" | grep -qE '^[0-9a-f]{64}$'; then
      err "starship 校验和文件格式异常: $(head -c 80 "$sums" 2>/dev/null || true)"
      rm -rf "$tmp"
      return 1
    fi
    actual="$(sha256_of "$tgz" | awk '{print $1}')"
    if [ "$expected" != "$actual" ]; then
      err "starship sha256 校验失败: 期望 ${expected} 实际 ${actual}（拒绝安装）"
      rm -rf "$tmp"
      return 1
    fi
    ok "starship sha256 校验通过: ${actual}"
  fi

  if ! tar -xzf "$tgz" -C "$tmp" starship || [ ! -f "$tmp/starship" ]; then
    err "starship tarball 解压失败"
    rm -rf "$tmp"
    return 1
  fi
  mkdir -p "$HOME/.local/bin" || { err "无法创建 $HOME/.local/bin"; rm -rf "$tmp"; return 1; }
  if ! install -m 0755 "$tmp/starship" "$HOME/.local/bin/starship"; then
    err "starship 安装到 $HOME/.local/bin 失败"
    rm -rf "$tmp"
    return 1
  fi
  rm -rf "$tmp"
  ok "starship 安装完成: $(starship --version | head -1) → $HOME/.local/bin/starship"
  return 0
}

# ---------- 4. JetBrainsMonoNL Nerd Font Mono ----------
# 目标字族只存在于 nerd-fonts 修补产物（JetBrainsMonoNLNerdFontMono-*.ttf），
# 官方 JetBrains/JetBrainsMono 仓库（未修补）无法替代。
# 下载策略（按优先级）：
#   Tier 0: 仓库自带 files/vendor/fonts/ 16 字重（本地优先，对 SHA256SUMS 校验，零网络）
#   Tier A: jsdelivr CDN 直取仓库内单个 TTF（实测 fastly 节点 ~800KB/s，文件小、免解压）
#   Tier B: 官方 release zip 经 GitHub 代理回退（兜底）
# 单源超时缩短、总预算封顶；全部失败时明确报错降级（由 main 提示手动安装）。
FONT_FACES=(Regular Bold Italic BoldItalic Light LightItalic Medium MediumItalic \
            SemiBold SemiBoldItalic ExtraBold ExtraBoldItalic Thin ThinItalic \
            ExtraLight ExtraLightItalic)
FONT_BUDGET=540   # 字体阶段总时长预算（秒），超时明确降级

# 校验 TTF 魔数（00010000 / OTTO / true），防止拿到 HTML 错误页
is_ttf() {
  local m
  m="$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n')"
  case "$m" in 00010000|4f54544f|74727565) return 0 ;; *) return 1 ;; esac
}

# 字体已装判定 / fontconfig 刷新 / 它字族清场 —— macOS 与 Linux 行为不同
font_installed() { # $1 = 字体目录
  if [ "$PLATFORM" = "macos" ]; then
    # macOS 无 fontconfig：以目录内目标字族 TTF 文件为准（拷贝进 ~/Library/Fonts 即被系统识别）
    ls "$1"/JetBrainsMonoNLNerdFontMono-*.ttf >/dev/null 2>&1
  else
    command -v fc-list >/dev/null 2>&1 \
      && [ "$(fc-list | grep -c 'JetBrainsMonoNL Nerd Font Mono' || true)" -ge 1 ]
  fi
}

font_refresh() { # $1 = 字体目录
  [ "$PLATFORM" = "macos" ] && return 0
  fc-cache -f "$1" >/dev/null 2>&1 || true
}

font_drop_others() { # $1 = 字体目录
  # ~/Library/Fonts 是用户共享字体目录：macOS 上绝不能清掉用户已有的其它字体
  [ "$PLATFORM" = "macos" ] && return 0
  find "$1" -maxdepth 1 -type f -name '*.ttf' ! -name 'JetBrainsMonoNLNerdFontMono-*.ttf' -delete
}

install_font() {
  local dest
  if [ "$PLATFORM" = "macos" ]; then
    dest="$HOME/Library/Fonts"
  else
    dest="$HOME/.local/share/fonts/JetBrainsMonoNL"
  fi
  mkdir -p "$dest"
  # 幂等：目标字族已就位则跳过下载
  if font_installed "$dest"; then
    ok "字体已存在（JetBrainsMonoNL Nerd Font Mono），跳过下载"
    return 0
  fi
  local start=$SECONDS
  local budget_hit=0

  # ----- Tier 0: 本地 vendor（仓库自带 16 字重，零网络）-----
  # 逐文件对 SHA256SUMS 验证（完整性），任一缺失/损坏则整体放弃、清场回退网络
  local vf="$VEND_DIR/fonts" f src actual vend_ok vend_hash_ok
  vend_ok=1
  for f in "${FONT_FACES[@]}"; do
    [ -f "$vf/JetBrainsMonoNLNerdFontMono-${f}.ttf" ] || { vend_ok=0; break; }
  done
  if [ "$vend_ok" = 1 ]; then
    vend_hash_ok=1
    for f in "${FONT_FACES[@]}"; do
      src="$vf/JetBrainsMonoNLNerdFontMono-${f}.ttf"
      actual="$(sha256_of "$src" | awk '{print $1}')"
      if ! grep -qF "$actual" "$VEND_DIR/SHA256SUMS" 2>/dev/null; then
        warn "本地 vendor 字体哈希不在 SHA256SUMS 中（${f}，疑似损坏），回退网络下载"
        vend_hash_ok=0
        break
      fi
      if ! cp -f "$src" "$dest/JetBrainsMonoNLNerdFontMono-${f}.ttf"; then
        warn "拷贝 vendor 字体失败（${f}），回退网络下载"
        vend_hash_ok=0
        break
      fi
    done
    if [ "$vend_hash_ok" = 1 ]; then
      # 清掉其它字族，保证"只安装 JetBrainsMonoNL Nerd Font Mono"
      font_drop_others "$dest"
      font_refresh "$dest"
      if font_installed "$dest"; then
        ok "字体安装完成（本地 vendor，零下载，$((SECONDS - start))s）→ $dest"
        return 0
      fi
      warn "vendor 字体已拷贝但系统未识别，回退网络下载"
    fi
    # 校验/拷贝中断或未识别：清掉半成品，交给网络路径重下
    find "$dest" -maxdepth 1 -type f -name 'JetBrainsMonoNLNerdFontMono-*.ttf' -delete
  fi

  # ----- Tier A: jsdelivr CDN 直取仓库内已修补 TTF -----
  local v p url out i f base all_ok
  for p in "https://fastly.jsdelivr.net/gh" "https://cdn.jsdelivr.net/gh"; do
    for v in "${NF_VERSIONS[@]}"; do
      if [ $((SECONDS - start)) -ge "$FONT_BUDGET" ]; then budget_hit=1; break; fi
      base="${p}/ryanoasis/nerd-fonts@${v}/patched-fonts/JetBrainsMono/NoLigatures"
      all_ok=1
      i=0
      for f in "${FONT_FACES[@]}"; do
        i=$((i+1))
        if [ $((SECONDS - start)) -ge "$FONT_BUDGET" ]; then
          warn "字体下载已超预算 ${FONT_BUDGET}s，停止当前源"
          all_ok=0; budget_hit=1; break
        fi
        out="$dest/JetBrainsMonoNLNerdFontMono-${f}.ttf"
        url="${base}/JetBrainsMonoNLNerdFontMono-${f}.ttf"
        log "下载字体 ${i}/${#FONT_FACES[@]}: ${v}/${f} ← ${base%%/gh*}"
        if ! curl -fsSL --connect-timeout 8 --max-time 120 -o "$out.tmp" "$url" \
           || ! is_ttf "$out.tmp"; then
          rm -f "$out.tmp"; all_ok=0; break
        fi
        mv -f "$out.tmp" "$out"
      done
      if [ "$all_ok" = 1 ]; then
        font_drop_others "$dest"
        font_refresh "$dest"
        if font_installed "$dest"; then
          ok "字体安装完成（${v} / jsdelivr，耗时 $((SECONDS - start))s）→ $dest"
          return 0
        fi
        warn "jsdelivr 字体已下载但系统未识别，继续回退"
      fi
      [ "$budget_hit" = 1 ] && break
    done
    [ "$budget_hit" = 1 ] && break
  done

  # ----- Tier B: 官方 release zip 经 GitHub 代理回退 -----
  # JetBrainsMonoNL.zip 在所有版本中均不存在（官方命名如此），只取 JetBrainsMono.zip
  local tmp; tmp="$(mktemp -d "${TMPDIR:-/tmp}/omm-font.XXXXXX")" \
    || { err "无法创建临时目录（mktemp -d 失败）"; return 1; }
  for p in "${PROXIES[@]}"; do
    for v in "${NF_VERSIONS[@]}"; do
      if [ $((SECONDS - start)) -ge "$FONT_BUDGET" ]; then
        break 2
      fi
      url="${p}https://github.com/ryanoasis/nerd-fonts/releases/download/${v}/JetBrainsMono.zip"
      out="${tmp}/${v}-JetBrainsMono.zip"
      log "尝试下载字体 zip: ${url}"
      if curl -fsSL --retry 1 --connect-timeout 8 --max-time 300 \
              -C - -o "$out" "$url" >/dev/null 2>&1 \
         && unzip -tqq "$out" >/dev/null 2>&1; then
        # 只取目标字族（NL=无连字, Mono=等宽）
        unzip -o -j "$out" 'JetBrainsMonoNLNerdFontMono-*.ttf' -d "$dest" >/dev/null || true
        # 清掉同包内其它字族，保证"只安装 JetBrainsMonoNL Nerd Font Mono"
        font_drop_others "$dest"
        font_refresh "$dest"
        if font_installed "$dest"; then
          rm -rf "$tmp"
          ok "字体安装完成（${v} / ${p:-直连}，耗时 $((SECONDS - start))s）→ $dest"
          return 0
        fi
        warn "zip 已下载但系统未识别，继续回退"
      fi
      rm -f "$out"
    done
  done
  rm -rf "$tmp"
  # 部分字族已装上（如预算中断于半途）：系统可识别即视为可用，但明确提示
  if font_installed "$dest"; then
    warn "字体仅部分下载成功（耗时 $((SECONDS - start))s），已装字族可满足提示符渲染，其余字重可稍后补装"
    return 0
  fi
  err "字体下载失败：已尝试 jsdelivr CDN + ${#PROXIES[@]} 代理 × ${#NF_VERSIONS[@]} 版本，总耗时 $((SECONDS - start))s"
  return 1
}

# ---------- 5. zsh 插件：autosuggestions ----------
install_plugins() {
  # 1) 优先 apt（Debian/Ubuntu 自带 zsh-autosuggestions，不需要连 GitHub）
  if [ "$PKG" = "apt" ]; then
    if dpkg -s zsh-autosuggestions >/dev/null 2>&1; then
      ok "zsh-autosuggestions 已安装 (apt)"
      return 0
    fi
    if DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y --no-install-recommends \
         zsh-autosuggestions >/dev/null 2>&1; then
      ok "已安装 zsh-autosuggestions (apt)"
      return 0
    fi
    warn "apt 安装 zsh-autosuggestions 失败，改用 git clone"
  fi

  # 2) 回退：git clone 到 ~/.zsh/zsh-autosuggestions（按代理顺序）
  local dest="$HOME/.zsh/zsh-autosuggestions"
  if [ -f "$dest/zsh-autosuggestions.zsh" ]; then
    ok "zsh-autosuggestions 已存在: $dest"
    return 0
  fi
  mkdir -p "$HOME/.zsh"
  local p url
  for p in "${PROXIES[@]}"; do
    url="${p}https://github.com/zsh-users/zsh-autosuggestions.git"
    log "尝试克隆 zsh-autosuggestions: ${url}"
    if git clone --depth 1 "$url" "$dest" >/dev/null 2>&1; then
      ok "已安装 zsh-autosuggestions → $dest"
      return 0
    fi
    rm -rf "$dest"
  done
  warn "zsh-autosuggestions 未装上（apt 与 git 克隆均失败；zshrc 有存在性判断，不影响其它功能）"
  return 1
}

# ---------- 6. 配置文件 ----------
install_config() {
  mkdir -p "$HOME/.config/starship"
  # 图标回填：demo.starship 是基准，防止配置文件里的 nerd font 私用区码位被清空
  if [ -f "$SCRIPT_DIR/patch-symbols.py" ] && command -v python3 >/dev/null 2>&1; then
    python3 "$SCRIPT_DIR/patch-symbols.py" "$FILES_DIR/starship.toml" "$FILES_DIR/starship-win.toml" || true
  fi
  install -m 0644 "$FILES_DIR/starship.toml" "$HOME/.config/starship.toml"
  install -m 0755 "$FILES_DIR/random-slogan.zsh" "$HOME/.config/starship/random-slogan.zsh"
  # 兼容上游 README 里的 random-slogan.sh 路径
  install -m 0755 "$FILES_DIR/random-slogan.zsh" "$HOME/.config/starship/random-slogan.sh"
  ok "已安装 ~/.config/starship.toml"
  ok "已安装 ~/.config/starship/random-slogan.zsh ( + .sh 兼容名 )"

  local rc="$HOME/.zshrc"
  if [ -f "$rc" ]; then
    local b="$HOME/.zshrc.bak.${TS}"
    cp "$rc" "$b"; ok "已备份原 ~/.zshrc → $b"
    if [ "$KEEP_ZSHRC" = 1 ]; then
      cat "$FILES_DIR/zshrc" >> "$rc"
      ok "已追加 starship 初始化到 ~/.zshrc"
    else
      install -m 0644 "$FILES_DIR/zshrc" "$rc"
      ok "已写入 ~/.zshrc"
    fi
  else
    install -m 0644 "$FILES_DIR/zshrc" "$rc"
    ok "已创建 ~/.zshrc"
  fi
}

# ---------- 7. 默认 shell ----------
set_default_shell() {
  if [ "$PLATFORM" = "macos" ]; then
    # macOS 自 10.15 起默认 shell 即 zsh，无需 chsh（chsh 还会触发 PAM/密码交互）
    log "macOS 默认 shell 已是 zsh，跳过 chsh"
    return 0
  fi
  local sh; sh="$(command -v zsh || true)"
  # 空壳防护：zsh 缺失时 chsh -s "" 会被静默接受，落出「已切换为  (sudo chsh)」的假成功
  if [ -z "$sh" ]; then
    warn "zsh 不在 PATH，跳过默认 shell 切换（先解决依赖安装）"
    return 1
  fi
  need_root "切换默认 shell" || return 1
  if chsh -s "$sh" "$USER" >/dev/null 2>&1; then
    ok "默认 shell 已切换为 $sh (chsh)"
  elif $SUDO chsh -s "$sh" "$USER" >/dev/null 2>&1; then
    ok "默认 shell 已切换为 $sh (sudo chsh，绕过 PAM 交互)"
  else
    warn "chsh 失败，可手动执行: sudo chsh -s $sh $USER"
  fi
}

# ---------- 目标用户属主校正 ----------
# root 装机到非 root 目标时，用户级文件（含 zsh/starship 运行期生成的
# .zcompdump / .zsh_history / 字体缓存）不能留 root 属主。
fix_target_owner() {
  [ "$(id -u)" -eq 0 ] || return 0
  [ "$TARGET_USER" != "root" ] || return 0
  local g p
  g="$(id -gn "$TARGET_USER")" || return 0
  for p in "$HOME/.local" "$HOME/.config" "$HOME/.zsh" \
           "$HOME/.zshrc" "$HOME"/.zshrc.bak.* "$HOME/.zsh_history" \
           "$HOME"/.zcompdump* "$HOME/.cache"; do
    [ -e "$p" ] || continue
    chown -R "$TARGET_USER:$g" "$p" 2>/dev/null || true
  done
}

# ---------- main ----------
main() {
  detect_platform
  case "$PLATFORM" in
    linux) ;;
    macos) log "macOS 分支：跳过 apt 源/依赖与 chsh，starship/字体/配置全量安装" ;;
    *)     die "不支持的平台：$(uname -s)" ;;
  esac

  # 关键依赖失败 = 终止（历史缺陷：warn 后“继续”，带病跑到 verify 才爆 FAIL）
  install_deps  || die "依赖未就绪：zsh 未装上或 apt 源不可用，终止安装（不再继续）"
  install_starship || die "starship 未装上：下载或 sha256 校验未通过，终止安装（不再继续）"
  # 字体 = 纯外观降级，可 warn（后果与补救已写明）；插件失败由 verify 附加 D 硬校验兜底，
  # 不允许出现“安装未成功，继续”式吞错（CI scan_clean 也盯这个模式）
  install_font || warn "字体未装上：提示符图标可能显示为方块，可稍后手动安装 JetBrainsMonoNL Nerd Font Mono"
  install_plugins || warn "zsh 插件未就绪（原因见上方输出），verify.sh 会校验该项并给出根因"
  install_config
  if [ "$CHANGE_SHELL" = 1 ]; then
    set_default_shell || true
  fi

  if [ "$RUN_VERIFY" = 1 ] && [ -x "$SCRIPT_DIR/verify.sh" ]; then
    echo
    "$SCRIPT_DIR/verify.sh" --user "$USER"
  fi
  # 验证期 zsh/starship 可能以执行身份生成 .zcompdump/.zsh_history，最后统一校正
  fix_target_owner
  echo
  log "完成。重新登录或执行 exec zsh 生效。"
}

main "$@"
