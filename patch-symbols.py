#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
patch-symbols.py —— 把 demo.starship 里被清空的 Nerd Font 图标回填到 starship.toml / starship-win.toml

设计原则：
  * 图标以「码位」方式构造（U+E606 之类），避免不同编辑器/终端把私用区字符弄丢。
  * 只改 [section] 内的 symbol / format 字段，按 section 精确定位，绝不全局替换。
  * 幂等：已经是目标码位的就跳过。
"""
import re
import sys

# section -> {字段名: 目标码位序列}
PATCH = {
    "git_branch":     {"symbol": [0xF418]},                       # oct-git_branch
    "nodejs":         {"symbol": [0xE718]},                       # dev-nodejs_small
    "c":              {"symbol": [0xE61E, 0x0020]},               # custom-c + 空格
    "rust":           {"symbol": [0xE7A8]},                       # dev-rust
    "golang":         {"symbol": [0xE627]},                       # seti-go
    "php":            {"symbol": [0xE608]},                       # seti-php
    "kotlin":         {"symbol": [0xE634]},                       # seti-kotlin
    "haskell":        {"symbol": [0xE61F]},                       # seti-haskell
    "python":         {"symbol": [0xE606]},                       # seti-python
    "swift":          {"symbol": [0xE755]},                       # dev-swift
    "docker_context": {"symbol": [0xF308]},                       # linux-docker
    "conda":          {"symbol": [0x0020, 0xF10C, 0x0020]},       # ' ' + fa-circle_o + ' '
}

# [time] 的 format：把中间的占位空白换成时钟图标 U+F43A
TIME_OLD = "'[[   $time ](fg:crust bg:lavender)]($style)'"
TIME_NEW = "'[[ " + chr(0xF43A) + " $time ](fg:crust bg:lavender)]($style)'"

SEC_RE = re.compile(r"^\s*\[([^\]]+)\]\s*$")
KV_RE = re.compile(r"^(\s*)([A-Za-z_0-9]+)(\s*=\s*)(['\"])(.*)\4(\s*)$")


def cps(seq):
    return "".join(chr(c) for c in seq)


def patch(path):
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()

    changed = []
    section = None
    for i, line in enumerate(lines):
        m = SEC_RE.match(line)
        if m:
            section = m.group(1).strip()
            continue
        if section in PATCH:
            km = KV_RE.match(line)
            if km and km.group(2) in PATCH[section]:
                field = km.group(2)
                want = cps(PATCH[section][field])
                cur = km.group(5)
                if cur != want:
                    lines[i] = f"{km.group(1)}{field}{km.group(3)}{km.group(4)}{want}{km.group(4)}"
                    changed.append(f"[{section}] {field}: {cur!r} -> {want!r}")

    # [time] format
    for i, line in enumerate(lines):
        if TIME_OLD in line:
            lines[i] = line.replace(TIME_OLD, TIME_NEW)
            changed.append(f"[time] format: 加入时钟图标 U+F43A")
            break

    if not changed:
        print(f"[skip] {path}: 已是目标状态")
        return False

    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"[patch] {path}")
    for c in changed:
        print(f"    {c}")
    return True


if __name__ == "__main__":
    targets = sys.argv[1:] or ["files/starship.toml", "files/starship-win.toml"]
    rc = 0
    for t in targets:
        try:
            patch(t)
        except FileNotFoundError:
            print(f"[miss] {t}: 文件不存在")
            rc = 1
    sys.exit(rc)
