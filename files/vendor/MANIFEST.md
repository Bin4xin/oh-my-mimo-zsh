# vendor 资产清单（provenance）

`install.sh` **本地优先、网络回退**：以下资产随仓库分发，命中时零下载；
网络路径仅作兜底（非 x86_64 Linux 平台、资产缺失/损坏时）。

## 资产

| 资产 | 版本 | 来源 | 上游验真 |
|---|---|---|---|
| `starship/starship-x86_64-unknown-linux-musl.tar.gz` | **v1.28.0** | `github.com/starship/starship/releases/download/v1.28.0/` | ✔ 上游发布 `.sha256`，本文件创建时比对一致 |
| `fonts/JetBrainsMonoNLNerdFontMono-*.ttf` ×16 | nerd-fonts **v3.5.1** | `fastly.jsdelivr.net/gh/ryanoasis/nerd-fonts@v3.5.1/patched-fonts/JetBrainsMono/NoLigatures/` | ✘ 上游不发布校验和；CI 每次抽查 1 个文件与 CDN 实算比对 |

完整性基线：[`SHA256SUMS`](SHA256SUMS)（`cd oh-my-mimo-zsh && sha256sum -c files/vendor/SHA256SUMS`）。
CI Stage 3 每次构建执行：① `sha256sum -c` 全量完整性；② starship 上游 `.sha256` 比对（验真）；
③ 字体 Regular 单文件与 jsdelivr 上游比对（验真）。

## 许可

- starship：MIT（© Starship Contributors）
- JetBrains Mono：SIL Open Font License 1.1
- Nerd Fonts 补丁产物：字体本身 OFL 1.1，补丁代码 MIT

## 升级流程

```bash
# 1) starship：换版本后同步改 install.sh 的 VEND_STARSHIP_VER 与本文件
V=v1.29.0 A=starship-x86_64-unknown-linux-musl.tar.gz
curl -fL -o files/vendor/starship/$A \
  "https://github.com/starship/starship/releases/download/$V/$A"
curl -fL "https://github.com/starship/starship/releases/download/$V/$A.sha256"  # 记下 hash 验证

# 2) 字体：按 nerd-fonts 版本重下 16 个字重（FONT_FACES 列表见 install.sh）
V=v3.5.1
for f in Regular Bold Italic BoldItalic Light LightItalic Medium MediumItalic \
         SemiBold SemiBoldItalic ExtraBold ExtraBoldItalic Thin ThinItalic \
         ExtraLight ExtraLightItalic; do
  curl -fL -o files/vendor/fonts/JetBrainsMonoNLNerdFontMono-$f.ttf \
    "https://cdn.jsdelivr.net/gh/ryanoasis/nerd-fonts@$V/patched-fonts/JetBrainsMono/NoLigatures/JetBrainsMonoNLNerdFontMono-$f.ttf"
done

# 3) 重算基线并自校验
find files/vendor/starship files/vendor/fonts -type f | sort | xargs sha256sum > files/vendor/SHA256SUMS
sha256sum -c files/vendor/SHA256SUMS
```

> 不要用 Git LFS：CNB / GitHub LFS 配额与子模块检出链路都会踩坑。
