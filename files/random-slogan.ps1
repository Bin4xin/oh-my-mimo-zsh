# ==============================================================================
#  random-slogan.ps1 —— 随机标语（Windows PowerShell 版）
#  与 random-slogan.zsh 同源：标语文本原样移植，仅换 shell 实现。
#  注：zsh 里 '' 是「闭合再开启引号」（撇号被丢弃），PowerShell 里 '' 是转义撇号，
#      因此 Windows 版会正常显示 you're 这类撇号。
#
#  【编码约定】本文件必须以「UTF-8 + BOM」保存，install.ps1 会强制按此编码落盘。
#      原因：Windows PowerShell 5.1 读取「无 BOM」的 .ps1 时，会按系统 ANSI 码页
#      解码（简体中文 Windows = GBK/CP936），中文注释与 emoji 全部变成乱码。
#      PS 5.1 与 PS 7 都尊重 BOM，因此统一按 UTF-8 解析，两边结果一致。
# ==============================================================================
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# 输出编码：starship 以管道方式读取本脚本的 stdout，并按 UTF-8 解码。
# Windows PowerShell 5.1 在 stdout 被重定向时，默认用系统 ANSI 码页输出，
# emoji / • 等非 ASCII 字符会被替换成 '?'。重定向时强制切到 UTF-8。
# （在终端里手工执行时不动编码，避免老版本 conhost 显示乱码）
# ---------------------------------------------------------------------------
if ([Console]::IsOutputRedirected) {
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $OutputEncoding = [Console]::OutputEncoding
    } catch {
        # 极少数环境不允许改编码，忽略（只影响 emoji 显示，不影响脚本功能）
    }
}

$expressions = @(
    '📣 What are Y0u f4cking barking ANDDDD Why So Serious?'
    '📣 We are all F4CKING SMALL-TOWN SWOT (LOUDLY).'
    '🥏 ૮₍ • ᴥ • ₎ა ~~APPEARANCE IS THE FIRST PRODUCTIVE FORCE~~; 🥏'
    # Self-deprecating test-taker series
    '📚 Good morning, test-takers! Another day of grinding for exam papers (sweating emoji).'
    '📚 Others graduate from top universities and join big tech, I graduate from a top university and end up screwing bolts in a factory – this is what you call a closed loop.'
    '📚 What''s wrong with being a small-town swot? At least I can still solve problems, what about you? You just lie flat (no mercy).'
    '📚 Back in the day, the teacher said knowledge changes destiny. Now my destiny has indeed changed – for the f***ing worse.'
    '📚 Doing problems until 3 a.m., look up at the mirror: Who the hell is that? Oh, it''s me, a test-taking machine with no future.'
    # Appearance/productivity meme extensions
    '💅 Appearance is the first productive force? Then with my looks, I must be negative productivity, should I pay the company to work here?'
    '💅 Bros, can I trade this face for an RTX 5090 D2? If not, I''ll come back and ask later.'
    '💅 Only the handsome ones have youth, the ugly ones just exist (lighting a cigarette).'
    '💅 Looked in the mirror today, system prompt: Your appearance balance is insufficient, please recharge ASAP.'
    '🤔 Don''t know, bump for help, +3, peace out.'
    '🤔 Front row selling snacks and drinks, please move your feet, comrade.'
    '🤔 You''re right, but Genshin Impact launch... (forgot the rest).'
    '🤔 Holy s***, a dog is barking! Oh sorry, it''s me barking.'
    '🤔 The classic of classics, "Small-town Swot" is here again, this is classic on top of classic.'
    # Angry bros special
    '🤬 You can you up? Oh you can''t, then why the f*** are you talking?'
    '🤬 Getting triggered? Already triggered? Suggest you check your blood pressure.'
    '🤬 No way, no way, does anyone really think swots should be wage slaves for life?'
    '🤬 Lol, you get a sense of superiority just from typing? Suggest you get your head checked.'
    # Cuckold/emotional vent literature (Tieba specialty)
    '🌿 So here''s the thing, my girlfriend... (can''t make it up, next person continue).'
    '🌿 Bros, I think I''ve been cheated on, but she''s really nice to me... oh it was just a dream, wake up, single dog.'
    '🌿 Today at a blind date, the girl asked for 300k bride price, I said I come from a small-town swot background, she said then you have to pay more.'
    '🌿 Three years together, today I found Genshin Impact on her phone, I''m devastated, bros is this normal?'
    # Grad school/civil service/job hunting dark jokes
    '📉 Failed grad school entrance exam, failed civil service exam, failed job hunt, now living off parents, my life is like a test paper with all wrong answers.'
    '📉 A master''s program that accepts scores of 300, and a vocational college that accepts scores of 300, what''s the difference? Oh, the difference is the former requires three more years of study.'
    '📉 Went for an interview today, HR asked what my specialty is, I said I''m good at taking tests, he laughed, I laughed, we all laughed.'
    '📉 Grad school = working for your advisor, working = working for your boss, test-taker = working for life – this is an identity equation.'
    # Abstract memes / mashups
    '🎣 Trolling, huh? Troll, just keep trolling, this fishhook is f***ing rusty.'
    '🎣 You''re right, but Vergil... (Devil May Cry meme).'
    '🎣 Holy s***, ice! Oh sorry, wrong set.'
    '🎣 Just asking, can test-takers be considered a profession now? Like with a license to work?'
    '🎣 Joke of the day: Hard work leads to success. Cold joke of the day: Doing tests can change your fate.'
    # Emo moments (breakdown literature)
    '😭 Studying late at night until I''m emo, open WeChat moments and see some rich kid showing off his new car, silently turn off phone, still have to get up early tomorrow to do problems.'
    '😭 Small-town swots do problems all their lives, only to find out the problems themselves are a scam.'
    '😭 My mom says the neighbor''s kid Er Gou only finished middle school and now runs a factory, and I, a graduate student, work for him – this is knowledge changing fate.'
    '😭 Broke down again today, but it''s okay, break down enough times and you get used to it (lighting a cigarette).'
    # Closing quotes / signatures
    '✍️ Thread closed, if you say more, you''re right. +1 +1 +1 +1 +1 +1 +1 +1 :DDD'
    '✍️ The above content is purely fictional, any resemblance is just you being a test-taker too.'
    '✍️ Tieba bros, the main thing is authenticity (even though it''s all made up).'
)

try {
    # 取一条（0 基索引）
    $chosen = $expressions[(Get-Random -Maximum $expressions.Count)]

    # 显示宽度按字素簇计（emoji 算 1 个），避免 UTF-16 代理对导致宽度算错
    function Get-DisplayLength([string]$s) {
        return [System.Globalization.StringInfo]::ParseCombiningCharacters($s).Count
    }
    function Get-DisplaySubstring([string]$s, [int]$n) {
        $idx = [System.Globalization.StringInfo]::ParseCombiningCharacters($s)
        if ($n -ge $idx.Count) { return $s }
        return $s.Substring(0, $idx[$n])
    }

    $len = Get-DisplayLength $chosen
    if ($len -gt 80) {
        $truncated = (Get-DisplaySubstring $chosen 80) + '...'
    } else {
        $spaces = 80 - $len
        $truncated = ((' ' * $spaces) + $chosen + (' ' * $spaces))
    }

    # 用 Write-Output 而非 [Console]::Out.Write：
    # 这样既能被 starship 以子进程 stdout 捕获，也能在 PowerShell 内 `$out = & script.ps1` 捕获。
    # starship 自定义模块会对输出做 trim()，尾随换行无影响。
    Write-Output ("• " + $truncated + " •")
} catch {
    # 失败时绝不往 stdout 写东西（starship 只取 stdout，写了脏数据会破坏提示符），
    # 诊断信息走 stderr，便于人工排查。
    [Console]::Error.WriteLine("[random-slogan] $($_.Exception.Message)")
}

