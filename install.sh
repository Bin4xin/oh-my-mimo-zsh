#!/usr/bin/env bash
# ==============================================================================
#  oh-my-mimo-zsh —— zsh + starship + JetBrainsMonoNL Nerd Font Mono 一键部署
#  完全非交互（无任何 y/N 提问），apt 走清华 TUNA，GitHub 资产走多级代理回退。
#
#  用法:
#     ./install.sh                 # 完整安装（默认）
#     ./install.sh --no-verify     # 安装后不跑验证
#     ./install.sh --keep-zshrc    # 不覆盖已有 ~/.zshrc（改为追加）
#     ./install.sh --no-shell      # 不改默认 shell
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES_DIR="$SCRIPT_DIR/files"
TS="$(date +%Y%m%d-%H%M%S)"

# GitHub 代理优先级：最快可用者在前（实测 ghfast.top 最快）
PROXIES=("https://ghfast.top/" "https://gh-proxy.com/" "https://ghproxy.net/" "")
# nerd-fonts 版本回退顺序
NF_VERSIONS=("v3.5.1" "v3.2.1" "v3.0.2" "v2.3.3")
# 资产名：官方文档写的是 JetBrainsMonoNL.zip，但该资产在所有版本中都不存在，
#         JetBrainsMono.zip 内含 JetBrainsMonoNLNerdFontMono-*.ttf（目标字族）
NF_ASSETS=("JetBrainsMonoNL.zip" "JetBrainsMono.zip")

RUN_VERIFY=1
KEEP_ZSHRC=0
CHANGE_SHELL=1
for arg in "$@"; do
  case "$arg" in
    --no-verify)  RUN_VERIFY=0 ;;
    --keep-zshrc) KEEP_ZSHRC=1 ;;
    --no-shell)   CHANGE_SHELL=0 ;;
    -h|--help)    sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

# ---------- 输出helpers ----------
log()  { printf '\033[1;36m[oh-my-mimo-zsh]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✔\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m  ✘\033[0m %s\n' "$*"; }
die()  { err "$*"; exit 1; }

# ---------- sudo ----------
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if sudo -n true 2>/dev/null; then
    SUDO="sudo -n"
  else
    SUDO="sudo"   # 可能需要交互输密码；无 root 时相关步骤会失败并跳过
  fi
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
    Darwin) PLATFORM="macos" ;;
  esac
  log "平台探测: $(uname -sr) → 分支=${PLATFORM} 包管理器=${PKG}"
}

# ---------- 1. apt 源 → 清华 TUNA ----------
setup_apt_mirror() {
  local mirror="https://mirrors.tuna.tsinghua.edu.cn/ubuntu/"
  local backed=()
  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    local b="/etc/apt/sources.list.d/ubuntu.sources.bak.${TS}"
    $SUDO cp /etc/apt/sources.list.d/ubuntu.sources "$b" && backed+=("$b:/etc/apt/sources.list.d/ubuntu.sources")
    $SUDO sed -i -E "s|^URIs:.*|URIs: ${mirror}|" /etc/apt/sources.list.d/ubuntu.sources
  fi
  if [ -f /etc/apt/sources.list ]; then
    local b="/etc/apt/sources.list.bak.${TS}"
    $SUDO cp /etc/apt/sources.list "$b" && backed+=("$b:/etc/apt/sources.list")
    $SUDO sed -i -E "s|(https?://)[^[:space:]]*/ubuntu/?|\1${mirror}|g" /etc/apt/sources.list
  fi
  if $SUDO apt-get update -y; then
    ok "apt 源已切换到 TUNA: ${mirror}"
  else
    warn "TUNA 源更新失败，回滚原始源后重试"
    local pair
    for pair in "${backed[@]}"; do
      $SUDO cp "${pair%%:*}" "${pair##*:}"
    done
    $SUDO apt-get update -y || { err "apt-get update 失败"; return 1; }
    warn "已回滚到原始 apt 源"
  fi
}

# ---------- 2. 依赖 ----------
install_deps() {
  case "$PKG" in
    apt)
      setup_apt_mirror || return 1
      DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y --no-install-recommends \
        zsh git curl unzip fontconfig python3 >/dev/null \
        && ok "已安装: zsh git curl unzip fontconfig python3"
      ;;
    dnf)    $SUDO dnf install -y zsh git curl unzip fontconfig python3 >/dev/null && ok "已安装依赖(dnf)" ;;
    pacman) $SUDO pacman -S --noconfirm zsh git curl unzip fontconfig python3 >/dev/null && ok "已安装依赖(pacman)" ;;
    *)      warn "未识别的包管理器，仅安装 curl/unzip（若缺失）" ;;
  esac
}

# ---------- 3. starship ----------
install_starship() {
  if command -v starship >/dev/null 2>&1; then
    ok "starship 已存在: $(starship --version | head -1)  ($(command -v starship))"
    return 0
  fi
  local inst; inst="$(mktemp)"
  local got=0
  if curl -fsSL --max-time 40 https://starship.rs/install.sh -o "$inst"; then
    got=1
  else
    local p
    for p in "${PROXIES[@]}"; do
      [ -z "$p" ] && continue
      if curl -fsSL --max-time 40 "${p}https://raw.githubusercontent.com/starship/starship/master/install.sh" -o "$inst"; then got=1; break; fi
    done
  fi
  [ "$got" = 1 ] || { warn "无法获取 starship 安装脚本"; return 1; }

  local base
  for base in "https://ghfast.top/https://github.com/starship/starship/releases" \
              "https://gh-proxy.com/https://github.com/starship/starship/releases" \
              "https://github.com/starship/starship/releases"; do
    log "尝试安装 starship，base-url=${base}"
    if INSTALL_DIR="$HOME/.local/bin" bash "$inst" --yes --base-url "$base" >/dev/null 2>&1; then
      export PATH="$HOME/.local/bin:$PATH"
      ok "starship 安装完成: $(starship --version | head -1) → $HOME/.local/bin/starship"
      return 0
    fi
  done
  warn "starship 安装失败"
  return 1
}

# ---------- 4. JetBrainsMonoNL Nerd Font Mono ----------
install_font() {
  local dest="$HOME/.local/share/fonts/JetBrainsMonoNL"
  mkdir -p "$dest"
  # 幂等：目标字族已就位则跳过下载
  if command -v fc-list >/dev/null 2>&1 \
     && [ "$(fc-list | grep -c 'JetBrainsMonoNL Nerd Font Mono' || true)" -ge 1 ]; then
    ok "字体已存在（JetBrainsMonoNL Nerd Font Mono），跳过下载"
    return 0
  fi
  local tmp; tmp="$(mktemp -d)"

  local p a v out url
  for p in "${PROXIES[@]}"; do
    for a in "${NF_ASSETS[@]}"; do
      for v in "${NF_VERSIONS[@]}"; do
        url="${p}https://github.com/ryanoasis/nerd-fonts/releases/download/${v}/${a}"
        out="${tmp}/${v}-${a}-$(printf %s "$p" | md5sum | cut -c1-8).zip"
        log "尝试下载字体: ${url}"
        if curl -fL --retry 2 --retry-delay 3 --connect-timeout 20 --max-time 2400 \
                -C - -o "$out" "$url" >/dev/null 2>&1 \
           && unzip -tqq "$out" >/dev/null 2>&1; then
          # 只取目标字族（NL=无连字, Mono=等宽）
          unzip -o -j "$out" 'JetBrainsMonoNLNerdFontMono-*.ttf' -d "$dest" >/dev/null
          # 清掉同包内其它字族，保证“只安装 JetBrainsMonoNL Nerd Font Mono”
          find "$dest" -maxdepth 1 -type f -name '*.ttf' ! -name 'JetBrainsMonoNLNerdFontMono-*.ttf' -delete
          fc-cache -f "$dest" >/dev/null 2>&1
          ok "字体安装完成（${v}/${a}）→ $dest"
          rm -rf "$tmp"
          return 0
        fi
        rm -f "$out"
      done
    done
  done
  rm -rf "$tmp"
  err "字体下载失败（已尝试 ${#PROXIES[@]} 代理 × ${#NF_ASSETS[@]} 资产 × ${#NF_VERSIONS[@]} 版本）"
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
  warn "zsh-autosuggestions 安装失败（zshrc 里做了存在性判断，不影响其它功能）"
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
  local sh; sh="$(command -v zsh)"
  need_root "切换默认 shell" || return 1
  if chsh -s "$sh" "$USER" >/dev/null 2>&1; then
    ok "默认 shell 已切换为 $sh (chsh)"
  elif $SUDO chsh -s "$sh" "$USER" >/dev/null 2>&1; then
    ok "默认 shell 已切换为 $sh (sudo chsh，绕过 PAM 交互)"
  else
    warn "chsh 失败，可手动执行: sudo chsh -s $sh $USER"
  fi
}

# ---------- main ----------
main() {
  detect_platform
  case "$PLATFORM" in
    linux) ;;
    macos) warn "当前为 macOS 分支：跳过 apt/字体手动安装逻辑，仅配置 starship 与配置目录" ;;
    *)     die "不支持的平台：$(uname -s)" ;;
  esac

  install_deps  || warn "依赖安装未完全成功，继续"
  install_starship || warn "starship 安装未成功，继续"
  [ "$PLATFORM" = "linux" ] && install_font || warn "字体需手动安装"
  install_plugins || warn "zsh 插件安装未成功，继续"
  install_config
  [ "$CHANGE_SHELL" = 1 ] && set_default_shell

  if [ "$RUN_VERIFY" = 1 ] && [ -x "$SCRIPT_DIR/verify.sh" ]; then
    echo
    "$SCRIPT_DIR/verify.sh"
  fi
  echo
  log "完成。重新登录或执行 exec zsh 生效。"
}

main "$@"
