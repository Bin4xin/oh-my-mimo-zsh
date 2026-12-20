#!/usr/bin/env bash
# ==============================================================================
#  oh-my-mimo-zsh —— 验证脚本（5 步核心检查 + 4 项附加检查）
#  非交互；任一核心检查失败时以非 0 退出码结束。
# ==============================================================================
set -uo pipefail

# ---------- --user <name>：以目标用户视角验证 ----------
# 目标用户经 getent 解析；不存在 → fatal exit 1（失败面用例 Y）
TARGET_USER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --user)   [ $# -ge 2 ] || { echo "--user 需要用户名参数" >&2; exit 2; }; TARGET_USER="$2"; shift 2 ;;
    --user=*) TARGET_USER="${1#--user=}"; shift ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

# ---------- set -u 兜底：容器/CI 中 USER、HOME 可能未绑定 ----------
# （历史缺陷：附加检查 B 引用 $USER 触发 "USER: unbound variable" 中断验证）
# 家目录/默认 shell 解析：Linux 用 getent，macOS 无 getent 改用 dscl
user_home() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" 2>/dev/null | cut -d: -f6 || true
  elif command -v dscl >/dev/null 2>&1; then
    dscl . -read "/Users/$1" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true
  else
    eval "printf '%s\n' ~$1" 2>/dev/null || true
  fi
}
user_shell() {
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$1" 2>/dev/null | cut -d: -f7 || true
  elif command -v dscl >/dev/null 2>&1; then
    dscl . -read "/Users/$1" UserShell 2>/dev/null | awk '{print $2}' || true
  else
    printf '%s' "${SHELL:-}"
  fi
}
case "$(uname -s)" in
  Darwin) PLATFORM="macos" ;;
  *)      PLATFORM="linux" ;;
esac

: "${USER:=$(id -un 2>/dev/null || printf 'root')}"
: "${HOME:=$(user_home "$USER")}"
: "${HOME:=/root}"
if [ -n "$TARGET_USER" ]; then
  th="$(user_home "$TARGET_USER")"
  if [ -z "$th" ] || [ ! -d "$th" ]; then
    printf '\033[1;31m  ✘\033[0m 目标用户不存在: %s（getent/dscl 无法解析其家目录）\n' "$TARGET_USER" >&2
    exit 1
  fi
  USER="$TARGET_USER"
  HOME="$th"
  # root 验证非 root 目标时，fontconfig 的 xdg 目录按目标用户解析
  export XDG_DATA_HOME="$HOME/.local/share"
fi
export USER HOME

export PATH="$HOME/.local/bin:$PATH"

PASS=0
FAIL=0
ok()   { printf '\033[1;32m  ✔ PASS\033[0m %s\n' "$*"; PASS=$((PASS+1)); }
bad()  { printf '\033[1;31m  ✘ FAIL\033[0m %s\n' "$*"; FAIL=$((FAIL+1)); }
info() { printf '\033[1;36m[oh-my-mimo-zsh]\033[0m %s\n' "$*"; }
head_() { printf '\033[1;36m── %s ──\033[0m\n' "$*"; }

echo
head_ "步骤 1/5：zsh 版本"
ZSH_OK=0
if out="$(zsh --version 2>&1)"; then
  echo "    $out"
  if echo "$out" | grep -qE 'zsh [0-9]'; then
    ok "zsh 可用：$(echo "$out" | head -1)"
    ZSH_OK=1
  else
    bad "zsh 版本输出异常"
  fi
else
  bad "zsh 未安装或无法执行"
fi

head_ "步骤 2/5：starship 版本"
if out="$(starship --version 2>&1)"; then
  echo "    $(echo "$out" | head -1)"
  echo "    路径: $(command -v starship)"
  echo "$out" | grep -qE '^starship [0-9]' && ok "starship 可用" || bad "starship 版本输出异常"
else
  bad "starship 未安装或无法执行"
fi

head_ "步骤 3/5：JetBrainsMonoNL Nerd Font Mono 字族"
if [ "$PLATFORM" = "macos" ]; then
  # macOS 无 fontconfig：以 ~/Library/Fonts 内目标字族文件为准
  faces="$(ls "$HOME/Library/Fonts"/JetBrainsMonoNLNerdFontMono-*.ttf 2>/dev/null | wc -l | tr -d ' ')"
  echo "    ~/Library/Fonts: ${faces} 个目标字重"
  if [ "${faces:-0}" -ge 1 ]; then ok "目标字族已安装（$faces 个字面）"; else bad "未找到 JetBrainsMonoNL Nerd Font Mono（~/Library/Fonts）"; fi
elif command -v fc-list >/dev/null 2>&1; then
  faces="$(fc-list | grep -c 'JetBrainsMonoNL Nerd Font Mono' || true)"
  echo "    fc-match: $(fc-match 'JetBrainsMonoNL Nerd Font Mono' 2>/dev/null)"
  echo "    faces   : $faces"
  if [ "$faces" -ge 1 ]; then ok "目标字族已安装（$faces 个字面）"; else bad "未找到 JetBrainsMonoNL Nerd Font Mono"; fi
else
  bad "fc-list 不可用（fontconfig 未安装）"
fi

head_ "步骤 4/5：交互式 zsh 解析 STARSHIP_CONFIG"
# zsh 缺失时直接定位到步骤 1，避免产出「<空>」这种看不出根因的误导性 FAIL
if [ "$ZSH_OK" -ne 1 ]; then
  bad "STARSHIP_CONFIG 未检查：zsh 不可用（根因见步骤 1）"
else
  # 交互式 zsh 的 stdout 会混入用户 zshrc 的 banner / [INF] / ANSI 噪声（真机 Catalina 实测：
  # 干净 zshrc 不会，自定义 zshrc 会），故只取最后一个「以 / 或 ~ 开头」的整行作为路径。
  cfg="$(zsh -i -c 'print -r -- "$STARSHIP_CONFIG"' 2>/dev/null | tr -d '\r' | awk '
    /^[[:space:]]*[\/~]/ { last = $0 }
    END { sub(/^[[:space:]]+/, "", last); sub(/[[:space:]]+$/, "", last); print last }')"
  echo "    ${cfg:-<空>}"
  if [ -n "$cfg" ] && [ -f "$cfg" ]; then
    ok "STARSHIP_CONFIG 指向有效文件"
    # 让后续 starship 调用与交互式 shell 用同一份配置（用户 zshrc 里 export 的那份）；
    # 否则 verify 进程内无该变量会退回默认 ~/.config/starship.toml 造成误判。
    [ -n "${STARSHIP_CONFIG:-}" ] || export STARSHIP_CONFIG="$cfg"
  else
    bad "STARSHIP_CONFIG 无效：${cfg:-<空>}"
  fi
fi

head_ "步骤 5/5：随机标语脚本"
if [ "$ZSH_OK" -ne 1 ]; then
  bad "标语脚本未检查：zsh 不可用（根因见步骤 1，脚本 shebang 为 /bin/zsh）"
elif [ -x "$HOME/.config/starship/random-slogan.zsh" ]; then
  slogan="$("$HOME/.config/starship/random-slogan.zsh" 2>&1)"
  echo "    $slogan"
  case "$slogan" in
    *"•"*) ok "标语脚本输出正常" ;;
    *)      bad "标语脚本输出异常" ;;
  esac
else
  bad "~/.config/starship/random-slogan.zsh 不存在或不可执行"
fi

# ---------------- 附加检查 ----------------
head_ "附加 A：starship 配置可解析"
# 每次运行独立临时文件：固定 /tmp 路径会与其它用户/root 的残留撞车（属主不同写不进）
verify_err="$(mktemp /tmp/omm-verify-err.XXXXXX 2>/dev/null || printf '/tmp/omm-verify-err.%s' "$$")"
if starship print-config >/dev/null 2>"$verify_err"; then
  ok "starship print-config 退出码 0"
else
  bad "starship print-config 解析失败"
fi
if [ -s "$verify_err" ]; then
  echo "    stderr:"; sed 's/^/      /' "$verify_err"
  bad "解析过程有 stderr 输出"
else
  ok "解析过程无 WARN/ERROR"
fi
rm -f "$verify_err"

head_ "附加 B：默认 shell"
cur="$(user_shell "$USER")"
echo "    $USER -> ${cur:-<空>}"
case "$cur" in */zsh) ok "默认 shell 已是 zsh" ;; *) bad "默认 shell 不是 zsh：${cur:-<空>（未设置/已清空）}" ;; esac

head_ "附加 C：提示符渲染（去掉 ANSI）"
raw_prompt="$(cd "$HOME" && starship prompt 2>/dev/null)"
if command -v python3 >/dev/null 2>&1; then
  prompt="$(printf '%s' "$raw_prompt" | python3 -c '
import sys,re
d=sys.stdin.buffer.read().decode("utf-8","replace")
d=re.sub(r"\x1b\[[0-9;]*[A-Za-z]","",d)
print("\n".join(l for l in d.splitlines() if l.strip()))
' 2>/dev/null)"
else
  # macOS 未装 CLT 时没有 python3；ANSI 序列不影响下面的子串 grep，直接用原始输出
  prompt="$raw_prompt"
fi
echo "$prompt" | sed 's/^/    /'
if echo "$prompt" | grep -q '❯❯❯'; then
  ok "提示符渲染成功（字符模块 [❯❯❯] 存在）"
else
  bad "提示符渲染异常"
fi

head_ "附加 D：zsh history 与 autosuggestions"
if [ "$ZSH_OK" -ne 1 ]; then
  # zsh 缺失时 HISTFILE 等必然为空，报出来只会掩盖根因（steps 4/5 已定位到步骤 1）
  bad "history 未检查：zsh 不可用（根因见步骤 1）"
  bad "zsh-autosuggestions 未检查：zsh 不可用（根因见步骤 1）"
else
  hist_vars="$(zsh -i -c 'printf "HISTFILE=%s\nHISTSIZE=%s\nSAVEHIST=%s\n" "$HISTFILE" "$HISTSIZE" "$SAVEHIST"' 2>/dev/null | tr -d '\r')"
  # 同样只取最后一次出现（噪声里若碰巧有同名前缀也不会串味），且不把整段噪声打到终端
  hf="$(printf '%s\n' "$hist_vars" | sed -n 's/^HISTFILE=//p' | tail -1)"
  hs="$(printf '%s\n' "$hist_vars" | sed -n 's/^HISTSIZE=//p' | tail -1)"
  sh_="$(printf '%s\n' "$hist_vars" | sed -n 's/^SAVEHIST=//p' | tail -1)"
  case "$hs"  in ''|*[!0-9]*) hs=0  ;; esac
  case "$sh_" in ''|*[!0-9]*) sh_=0 ;; esac
  echo "    HISTFILE=${hf:-<空>}"
  echo "    HISTSIZE=$hs"
  echo "    SAVEHIST=$sh_"
  if [ -n "$hf" ] && [ "$hs" -gt 0 ] && [ "$sh_" -gt 0 ]; then
    ok "history 已配置（持久化到 ${hf}，容量 ${hs}）"
  else
    bad "history 未配置（HISTFILE/HISTSIZE/SAVEHIST 为空或 0）"
  fi
  if zsh -i -c '[[ -n ${widgets[autosuggest-accept]} ]] || (( $+functions[_zsh_autosuggest_start] ))' >/dev/null 2>&1; then
    ok "zsh-autosuggestions 已加载"
  else
    bad "zsh-autosuggestions 未加载（Ubuntu: apt install zsh-autosuggestions；macOS: 重开终端由 zshrc 克隆）"
  fi
fi

echo
info "结果: PASS=$PASS  FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
