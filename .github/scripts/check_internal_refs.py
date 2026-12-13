# 由私有仓库 tools/public_comment_hygiene.py 生成（导出时自动复制）——
# 请勿在本仓库直接修改，改上游源。用法：python3 check_internal_refs.py . --check
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""公开树内部引用清洗器（public-trust-1，ADR 0085，2026-11-10）。

背景：公开导出树按既定政策须剥注释里的内部编号引用（ADR 码 / 审查车道码 /
工单号 / 票号——2026-11-05 拍板"剥 ADR/审计码/票号"），但 v1.0.0 首导出
未清洗、v1.0.1 只手工清了增量文件，公开 v1.0.2 树残留 596+ 审查码、175+
工单号、20+ ADR 码（2026-11-10 三路探查实证）。本工具把该政策机械化：
导出管线在 HMS 剥离后自动全树清洗，CI 用 --check 模式拦新增。

清洗边界（安全规则；v1.0.1 手工规则曾因激进正则破坏 YAML——analyze 60 错
事故，教训=只动注释 token、不动缩进与结构）：
  - 只处理注释上下文（// /* */ <!-- --> #），代码与字符串字面量不动；
  - 例外：app/test/**.dart 的测试展示串（group 名/reason）允许清洗——
    无断言依赖，公开树全量测试兜底；
  - 裸单字母+数字码与合法术语歧义——排除集：M2/M3（Material 2/3）、
    K3（Kimi K3 系模型名）、R8（ProGuard/R8）；%XX 百分号编码字节
    （%E4/%C3）负向断言排除；# 十六进制色值按"# 后无空格非注释"排除；
  - 日期叙事与中文注释按 2026-10-28 拍板保留（公开开发常态），不清洗；
  - 检测-only：官方闭源安装包解包产物的混淆标识符/路径（DETECT_ONLY）
    只在 --check 报失败，不自动改写——语义不可判定，检出交人工处置。

用法：
  python tools/public_comment_hygiene.py <导出树根目录>            # 就地清洗+报告
  python tools/public_comment_hygiene.py <目录> --check            # 只检不改，残留退出码 1
  python tools/public_comment_hygiene.py <目录> --report <文件>    # 替换清单落盘

本文件同时是公开库 CI 守卫（.github/scripts/check_internal_refs.py）的
唯一源——stage-public-extras.sh 负责复制，禁止双头维护。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

# ---- 扫描范围（按后缀 → 注释语法族）----
# .swift 与 .plist/.entitlements 随 iOS 适配进入导出范围（16 路对抗审查
# H5 扩展名盲区）：Swift 注释语法与 Dart/Kotlin 同族；plist/entitlements
# 是 XML 文档，`<!-- -->` 正是其注释语法。
# 发布预审（E 路）补：.strings（C 风格 /* */ 注释——InfoPlist.strings
# 的批次 slug 曾原样漏出）/.xcprivacy（XML）；.pbxproj/.xcscheme/
# .storyboard 当前零命中，一并纳入防未来（E 路实测无结构破坏）。
SLASH_EXT = {".dart", ".kt", ".kts", ".java", ".gradle", ".swift", ".strings"}    # // 行注释 + /* */ 块
# .pbxproj 不扫（发布预审公树冒烟实证撤回）：其 /* Begin/End section */
# 是段分隔标记而非注释——块注释逻辑会把段内数据行当注释清洗，破坏
# 工程注册表（AA51… in Resources 断言红）。
HASH_EXT = {".yaml", ".yml", ".properties", ".gitignore", ".cfg", ".toml"}
XML_EXT = {".xml", ".html", ".plist", ".entitlements", ".xcprivacy", ".xcscheme", ".storyboard"}

# 裸车道码排除集（与合法术语歧义，见文件头）。
BARE_EXCLUDE = {"M2", "M3", "K3", "R8"}

# 内部参考路径 → 对外可读措辞（中文注释语境；含 / 的路径类规则
# **只在注释模式生效**——字符串里的 '../tools/logs/x.txt' 是路径字面量
# 不是内部叙事，公开树曾把 design_guard_test 的落盘路径洗成 '../'。
REFS_MAP = [
    (re.compile(r"refs/ZCode\b"), "ZCode 官方开源实现"),
    (re.compile(r"refs/snapshot-3162\b"), "官方 3.16.2 源码快照"),
    (re.compile(r"refs/snapshot-3171\b"), "官方 3.17.1 源码快照"),
    (re.compile(r"refs/new-snapshot\b"), "官方最新源码快照"),
    (re.compile(r"refs/app\b"), "官方 app 源码"),
    (re.compile(r"refs/zemote\b"), "zemote 参考仓库"),
    (re.compile(r"refs/paseo\b"), "paseo 参考仓库"),
    (re.compile(r"refs/[A-Za-z0-9_./-]+"), "参考源码快照"),
    # 内部计划文档路径（slug 无数字形态，ios-adaptation-\d+ 白名单盖不住）。
    (re.compile(r"docs/ios-adaptation-plan\.md"), "iOS 适配批次表"),
]

# 审查圈号轮次码的原子码（审查②M1 / 审查③中-8 / 对抗审查③高危）：
# ASCII 车道码，或中文等级±危+可选 -数字/字母尾缀。等级后紧跟 CJK 视为
# 正文（「对抗审查③中发现的问题」）不吞。
_REVIEW_GRADE = r"(?:高|中|低)"
_REVIEW_CODE = (r"(?:[A-R]\d{1,2}"
                r"|" + _REVIEW_GRADE + r"危?(?![\u4e00-\u9fff])(?:-?\d{1,2}[a-z]?)?)")

# 词级改写（两种模式都安全）：裸 "ADR" 一词指向内部决策日志——
# "回填此处+ADR 留痕" 这类无编号形态（终审必修 3）。
WORD_MAP = [
    # 散文式内部工作痕迹（公开同步终审 2026-11-11 抓出：票号正则
    # 拦不住无编号散文）。词级改写保语义去内部指向。

    (re.compile(r"\bADR\b(?!\s?\d)"), "决策记录"),
    (re.compile(r"评审核验(处置|加固)?批(（\d{4}-\d{2}-\d{2}）)?"), "复核批"),
    # 圈号轮次形先于通用「视觉审查」规则，防残留「视觉走查②」。
    (re.compile(r"视觉审查 ?[①-⑳]"), "视觉走查"),
    (re.compile(r"视觉审查必修(后的形态)?"), "视觉走查结论"),
    (re.compile(r"视觉审查 \d{3,4}"), "视觉走查"),
    (re.compile(r"视觉审查"), "视觉走查"),
    # 对抗审查的中文等级码（高1b/中2/低10——Swift/Dart 注释里成群出现）。
    # 只认「对抗审查+等级+数字」整串；不把「高\d」单列规则，避免误伤
    # 「提高2倍」这类正文（16 路对抗审查 H5 点名）。
    (re.compile(r"对抗审查(?:高|中|低)\d{1,2}[a-z]?"), "对抗审查发现"),
    # 「对抗审查 #N」编号形态与「回填」动词形态（2026-12-03 补：既有
    # 正则只认 高/中/低+数字 档位码，# 编号与散文形漏洗）。
    (re.compile(r"对抗审查 ?#\d{1,2}|对抗审查回填"), "对抗审查发现"),
    # 审查圈号轮次码（审查②M1 / 审查③中-8 / 对抗审查③高危 /
    # 审查④高6/③中5 / 裸「对抗审查③：」「（审查②）」）整段改写——
    # 不改写成空：测试展示串模式不动空括号，删除会留「（）」残壳；
    # 叙述词在注释/字符串两模式都干净（2026-12-03 漏洗补）。
    (re.compile(r"对抗审查 ?[①-⑳](?:" + _REVIEW_CODE + r"(?:/[①-⑳]?" + _REVIEW_CODE + r")*"
                r"|" + _REVIEW_GRADE + r"?(?![A-Za-z0-9\u4e00-\u9fff-]))"), "对抗审查发现"),
    (re.compile(r"审查 ?[①-⑳](?:" + _REVIEW_CODE + r"(?:/[①-⑳]?" + _REVIEW_CODE + r")*"
                r"|" + _REVIEW_GRADE + r"?(?![A-Za-z0-9\u4e00-\u9fff-]))"), "审查发现"),
    # 裸圈号+车道码残留（②M7/①H1——「审查②M7」剥码后的裸形）。圈号须
    # 紧贴车道码；独立 ①②③ 列举（带空格/圈号相邻）永不匹配。
    (re.compile(r"[①-⑳][A-R]\d{1,2}"), ""),
    (re.compile(r"素材补拍轮|素材英文轮|素材录制发现|宣传素材首拍"), "实测"),
    (re.compile(
        r"demo-mode-1|public-media-1(?:-r\d)?"
        r"|run-list-artifacts|dark-screenshots-rework"
    ), "演示模式批"),
    # 对抗审查 D-8 → CI 46 红修正（2026-11-14）：通用 slug 形态正则
    # 会误伤测试夹具标识符（turn-tail-5/command-42 等被洗成"早前批次"
    # 导致公树 CI 全红——私库绿因为清洗只作用于导出）。改白名单制：
    # 只改写已知批次 slug，新批次发版时补一个词即可。
    (re.compile(
        r"\b(?:"
        r"artifact-share-1|collect-entry-1|conversation-text-share-1"
        r"|topbar-live-badges-1|topbar-compact-1"
        r"|acceptance-fix-106-[12]|downloads-hub-1|run-list-artifacts"
        r"|adversarial-fix-106"
        r"|issue13-startplan"
        # iOS 适配批次（16 路对抗审查 H5）：ios-adaptation-N 已随 app/ios
        # 进导出范围；fix-ios-review-N 为即将落地的修复批 slug，先登记防漏。
        r"|ios-adaptation-\d+|fix-ios-review-\d+"
        # 发布预审（五方向双盲 E 路量化：基线为零、本批引入）：107 批
        # slug 及其缩写。
        r"|protocol-consume-107(?:-fix-\d+)?|107-fix"
        # 营销领取卡/审查修复/工作流 parity/新功能引导批（2026-12-03 补
        # 登记：app_state/marketing 系注释与 pf 批测试注释在用；
        # marketing-claim-review-1 为同族复审批，一并防漏）。
        r"|marketing-claim-1|marketing-claim-review-1|pf6-pf7-fixes-1"
        r"|pf8-pf12-zcode-412-parity-1|whats-new-1|review-fix-1012"
        # 同族扫描补齐（2026-12-03 任务外发现）：复检/收起批与双栏收起批。
        # 长复合 slug 必须排在裸 collapse-1/review-1 之前——\b 在 "-" 处
        # 成立，短 slug 会抢先吃掉复合 slug 的尾部。
        r"|dual-pane-collapse-1|marketing-claim-collapse-1"
        r"|collapse-1|review-1"
        r")\b"
    ), "早前批次"),
    # 发布预审拍板 1A：清「新类别」——版本批次叙述（\d.\d.\d 批→后续
    # 版本同匹配）、圈号规格码（⑤A/⑥B/⑧ 等——与维护者对话的功能
    # 编号，公开注释无意义）、审查形态码（V1/V2/V3、洞①-⑳、三洞）、
    # iOS 批字母（D 批/D-H 批/批三——slug 清后残留的字母尾巴）。
    # 基线存量（裸「对抗审查/用户拍板」等）按 2026-10-28 既有拍板保留。
    (re.compile(r"\d+\.\d+\.\d+ 批"), "早前批次"),
    (re.compile(r"[⑤⑥⑦⑧⑨⑩⑪][AB]?"), ""),
    # V[123] 不设通用规则（误伤实证：「V2 登录」=OAuth V2 合法术语，
    # 自测套钉死）——V 形态码在源头注释手写为中文化。

    (re.compile(r"三洞[①②③]?|洞[①-⑳]"), ""),
    (re.compile(r"，?[A-J](?:-[A-J])? 批"), ""),
    (re.compile(r"批[一二三四五]"), ""),
    # 内部验收/拍板叙事（终审口径：开发过程叙述不入公开注释）。
    (re.compile(r"用户 \d{4}-\d{2}-\d{2} 拍板"), "设计定稿"),
    (re.compile(r"真机验收实录|真机验收反馈"), "实测反馈"),
]

# 直接删除的内部产物名（docs/ 前缀形在前，防裸名先匹配留下 "docs/" 残片；
# 仅注释模式——字符串模式删路径字面量风险同上）。
DROP_TOKENS = [
    re.compile(r"tools?/logs/[^\s，。）;；、\"']*"),
    re.compile(r"docs/[a-z0-9.-]*2026-[0-9]{2}-[0-9]{2}[a-z0-9.-]*"),
    re.compile(r"handoff-2026-[0-9a-z-]*"),
    re.compile(r"(?:visual|human-eye)-retro-\d+"),
]

# 编号码族：token 整体删除（顺序敏感——复合形先于裸形）。
# [①-⑳]* 后缀把紧贴 token 的圈号序数一并带走（A6① → 整体删除）；
# 独立的 ①②③ 列举不挂任何模式，永不动。
# 边界用显式 ASCII 类而非 \b——Python 的 \w 含圈号数字（U+2460 系），
# \b 在 "6|①" 处不成立，后缀会静默失配（红绿抓出）。
_L, _R = r"(?<![A-Za-z0-9_])", r"(?![A-Za-z0-9_])"
_C = "[①-⑳]*"
CODE_TOKENS = [
    (re.compile(r"ADR ?\d{3,4}(?:/ ?\d{3,4})*(?::\d+)?"), "ADR 码"),
    (re.compile(r"§\d+(?:[.\-]\d+)*"), "内部文档节号"),
    (re.compile(r"→0\d{3}\b"), "ADR 裸码速记"),
    (re.compile(r"(?<![0-9A-Za-z])/0\d{3}\b"), "ADR 裸码速记"),
    (re.compile(_L + r"[A-R]\d{1,2}-P\d+(?:-\d+)*" + _R + _C), "车道-子项码"),
    (re.compile(_L + r"[A-R]\d{1,2}-\d{1,2}" + _R + _C), "车道-序号码"),
    (re.compile(_L + r"[A-R]-\d{1,2}" + _R + _C), "车道-序号短码"),
    (re.compile(_L + r"P\d{1,2}-\d{1,2}" + _R + _C), "P 车道码"),
    (re.compile(r"(?<![A-Za-z0-9_])VR-\d+[a-z]?(?![A-Za-z0-9])"), "视觉审查票号"),
    (re.compile(r"(?<![A-Za-z0-9_])PF-\d+(?![A-Za-z0-9])"), "缺陷账本票号"),
    (re.compile(_L + r"S\d{2}" + _R + _C), "游览场景码"),
    (re.compile(r"(?<!\d)180\d\d(?!\d)"), "批次工单号"),
]
# 裸字母+数字码（带排除集与 % 负向断言；显式边界已排除 0xC3/A2DP 类）。
BARE_LANE = re.compile(r"(?<![%A-Za-z0-9_])[A-R]\d{1,2}(?![A-Za-z0-9_])" + _C)

# ---- 检测-only 规则（--check 报失败；**不自动改写**，交人工处置）----
# 官方闭源安装包解包产物的混淆标识符与内部产物路径——出现在导出树任何
# 位置（注释/字符串/代码）都属泄漏，但无法安全自动改写：短标识符语义
# 不可判定、路径是字面量。整行扫描（不限注释）——这些 token 不应有
# 任何形态的公开存在；被清洗规则改写过的行不重复报（已在改写清单）。
# 取舍（2026-12-03）：`par` 实测误报（pf11 夹具 run-par/ep-par 是数据
# 串）、`o_n` 零命中且 x_y 单字母蛇形形态过泛——两枚排除；`nar` 保留
# （subagents_page 官方对位注释唯一真实命中、独立词无歧义）。路径与
# chunk/styles/installer 哈希段足够独特，保留。
DETECT_ONLY = [
    (re.compile(r"\bQwe\b|\bFBs\b|\bwUr\b|\bNUr\b|\bzAl\b|\bN4t\b|\bIVe\b|\bnar\b"),
     "闭源产物混淆标识符"),
    (re.compile(r"\bhost/index\.js\b|\bzcode\.cjs\b|\bchunk-LKZBOKT2\b"
                r"|\bstyles-CcuRr74i\b|\binstaller-4120\b|\binstaller-4000\b"
                r"|refs/snapshot"),
     "闭源产物路径"),
]

# ---- 标点收敛（全角/半角成对，迭代至稳定）----
# 字符串模式下跳过的标点规则下标（改写语义可能损伤数据串）：
# 0=空括号删除（'（…）' 键形态）、2/3=括号内前导标点剥离。其余收敛
# 对数据串无损（空白/重复标点归一）。
STRING_UNSAFE_PUNCT = {0, 1, 2, 3}

PUNCT_CLEANUPS = [
    (re.compile(r"（\s*(?:见|参见|详见|参考|同|按)?\s*）"), ""),
    (re.compile(r"\(\s*(?:see|cf\.?|ref\.?)?\s*\)"), ""),
    (re.compile(r"（\s*[、,，/;；:：]\s*"), "（"),
    (re.compile(r"\(\s*[,/;:]\s*"), "("),
    (re.compile(r"\s*[、,，]\s*）"), "）"),
    (re.compile(r"\s*[,/]\s*\)"), ")"),
    (re.compile(r"（）|\(\)|【\s*】"), ""),
    (re.compile(r"[，,]\s*[，,]"), "，"),
    # token 删除后的跨标点残留（「A，PF-7；」→「A；」）。
    (re.compile(r"[，,]\s*[；;]"), "；"),
    (re.compile(r"[、]\s*[、]"), "、"),
    (re.compile(r"（\s*/\s*）"), ""),
    (re.compile(r"（\s*（"), "（"),
    (re.compile(r"）\s*）"), "）"),
    (re.compile(r"（[ \t]+"), "（"),
    (re.compile(r"\s+）"), "）"),
    (re.compile(r"\s+\)"), ")"),
    (re.compile(r"\s+，"), "，"),
    (re.compile(r"\s+。"), "。"),
    (re.compile(r"\s+；"), "；"),
    (re.compile(r"[ \t]{2,}"), " "),
    (re.compile(r"[ \t]+$"), ""),
]

# 整行注释清洗后只剩装饰时丢弃（块注释内与含界定符的行不丢）。
EMPTY_BODY = re.compile(r"^[\s：:，,、/;；()（）【】─—\-*。.\u3000]*$")


class Hit:
    __slots__ = ("path", "line", "before", "kind")

    def __init__(self, path: str, line: int, before: str, kind: str):
        self.path, self.line, self.before, self.kind = path, line, before, kind


def scrub_segment(seg: str, in_string: bool = False) -> tuple[str, str | None]:
    """清洗一段纯注释/字符串文本。返回 (新文本, 命中码族或 None)。

    in_string=True（app/test 展示串）：只清洗"永不可能是合法数据"的码族
    ——ADR 码/节号/箭头裸码/VR/PF/工单号/产物名/refs。裸车道码与
    X#-P#-# 族**退出字符串模式**：'Q1'/'Q2' 是协议载荷的问题键、
    'B2' 类短串可作夹具数据（公开树 analyze 曾现 equal_keys——
    {'Q1':'b','Q2':'x,y'} 被洗成 {'':'b','':'x,y'} 且测试因输入断言
    同损而仍绿，夹具形状掩盖，public-trust-1 抓出）。
    """
    orig = seg
    kind = None

    def mark(name: str) -> None:
        nonlocal kind
        kind = kind or name

    for pat, repl in WORD_MAP:
        if pat.search(seg):
            seg = pat.sub(repl, seg)
            mark("裸 ADR 词")
    if not in_string:
        for pat, repl in REFS_MAP:
            if pat.search(seg):
                seg = pat.sub(repl, seg)
                mark("refs 路径")
        for pat in DROP_TOKENS:
            if pat.search(seg):
                seg = pat.sub("", seg)
                mark("内部产物名")
    string_safe_names = {"ADR 码", "内部文档节号", "ADR 裸码速记",
                         "视觉审查票号", "缺陷账本票号", "批次工单号"}
    for pat, name in CODE_TOKENS:
        if in_string and name not in string_safe_names:
            continue
        if pat.search(seg):
            seg = pat.sub("", seg)
            mark(name)
    if not in_string and BARE_LANE.search(seg):
        def _bare(m: re.Match) -> str:
            return m.group(0) if m.group(0).rstrip("①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳") in BARE_EXCLUDE else ""
        seg = BARE_LANE.sub(_bare, seg)
        if not kind and any(t.rstrip("①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳") not in BARE_EXCLUDE
                            for t in BARE_LANE.findall(orig)):
            mark("裸车道码")
    if seg == orig:
        return orig, None
    for _ in range(4):
        prev = seg
        for i, (pat, repl) in enumerate(PUNCT_CLEANUPS):
            if in_string and i in STRING_UNSAFE_PUNCT:
                continue
            seg = pat.sub(repl, seg)
        if not in_string:
            # 注释模式：被删 token 遗留的 CJK 间孤立斜杠（"审查 / 修正"
            # ← "审查 Q1 P2-1 / Q2 P1-1 修正"）收敛为顿号；字符串是数据不动。
            # 尾侧空白可不在（"\s+）" 先收掉了 " / ）" 的尾空格）。
            seg = re.sub(r"(?<=[\u4e00-\u9fff])\s+/\s*(?=[\u4e00-\u9fff）)])", "、", seg)
        # 行首孤立的装饰（token 原在行首：A3：xxx → ：xxx → xxx）。
        seg = re.sub(r"^[\s：:，,、/;；]+", "", seg)
        if seg == prev:
            break
    return seg, kind


def find_line_comment_slash(text: str) -> int:
    """// 注释起点（字符串内的 // 不算，如 URL）。无则 -1。"""
    i, n, quote = 0, len(text), None
    while i < n:
        ch = text[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif text.startswith("//", i):
            return i
        elif text.startswith("/*", i):
            return i
        i += 1
    return -1


def find_line_comment_hash(text: str) -> int:
    """# 注释起点。要求 # 位于行首或空白后，且后跟空白/行尾——
    排除 #F8F8F8 色值与 value#tag 形态。"""
    i, n, quote = 0, len(text), None
    while i < n:
        ch = text[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == "#":
            prev_ok = i == 0 or text[i - 1] in " \t"
            next_ok = i + 1 >= n or text[i + 1] in " \t"
            if prev_ok and next_ok:
                return i
        i += 1
    return -1


def scrub_dart_string_literals(code: str) -> tuple[str, bool]:
    """清洗一行 Dart 代码内的字符串字面量（测试展示串场景）。"""
    out, i, n, touched = [], 0, len(code), False
    while i < n:
        ch = code[i]
        if ch not in ("'", '"'):
            out.append(ch)
            i += 1
            continue
        quote = ch
        j, buf = i + 1, []
        while j < n:
            cj = code[j]
            if cj == "\\" and j + 1 < n:
                buf.append(code[j:j + 2])
                j += 2
                continue
            if cj == quote:
                break
            buf.append(cj)
            j += 1
        inner = "".join(buf)
        cleaned, _ = scrub_segment(inner, in_string=True)
        if cleaned != inner:
            touched = True
            cleaned = cleaned.lstrip()
        out.append(quote + cleaned + quote if j < n else quote + cleaned)
        i = j + 1 if j < n else n
    return "".join(out), touched


def split_eol(line: str) -> tuple[str, str]:
    for eol in ("\r\n", "\n"):
        if line.endswith(eol):
            return line[:-len(eol)], eol
    return line, ""


def process_file(path: Path, rel: str, check_only: bool, hits: list[Hit]) -> bool:
    """返回 True=文件有改动/命中。check_only 只记录不写。"""
    suffix = path.suffix.lower()
    if suffix in SLASH_EXT:
        family = "slash"
    elif suffix in HASH_EXT:
        family = "hash"
    elif suffix in XML_EXT:
        family = "xml"
    else:
        return False

    try:
        text = path.read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        return False
    lines = text.splitlines(keepends=True)
    dropped: set[int] = set()
    in_block = False  # /* */ 或 <!-- --> 块内
    changed = False

    for ln, line in enumerate(lines, 1):
        body, eol = split_eol(line)
        code_part, comment_part = body, ""

        if family == "xml":
            if in_block:
                end = body.find("-->")
                comment_part, code_part = body, ""
                in_block = end == -1
            elif "<!--" in body:
                start = body.find("<!--")
                end = body.find("-->", start)
                code_part, comment_part = body[:start], body[start:]
                in_block = end == -1
        elif family == "slash":
            if in_block:
                end = body.find("*/")
                comment_part, code_part = body, ""
                in_block = end == -1
            else:
                idx = find_line_comment_slash(body)
                if idx >= 0:
                    code_part, comment_part = body[:idx], body[idx:]
                    in_block = body.startswith("/*", idx) and "*/" not in body[idx + 2:]
        else:  # hash
            idx = find_line_comment_hash(body)
            if idx >= 0:
                code_part, comment_part = body[:idx], body[idx:]

        new_comment = None
        kind = None
        if comment_part:
            m = re.match(r"^(\s*)((?:/+|#|\*))(\s?)(.*)$", comment_part)
            if m and m.group(4) != "":
                seg, kind = scrub_segment(m.group(4))
                if seg != m.group(4):
                    new_comment = m.group(1) + m.group(2) + m.group(3) + seg
            elif family == "xml":
                # xml 行：<!-- 可能独占开行——先剥 <!-- 与可选 --> 再洗，
                # 否则行首孤立冒号清理被 "<!--" 挡住（终审建议："<！-- ：关闭…"）。
                m2 = re.match(r"^(\s*<!--\s*)(.*?)(\s*-->\s*)$", comment_part, re.S)
                if not m2:
                    m2 = re.match(r"^(\s*<!--\s*)(.*)$", comment_part)
                if m2 and m2.group(2):
                    seg, kind = scrub_segment(m2.group(2))
                    if seg != m2.group(2):
                        new_comment = m2.group(1) + seg + (m2.group(3) if m2.lastindex >= 3 else "")
                else:
                    seg, kind = scrub_segment(comment_part)
                    if seg != comment_part:
                        new_comment = seg
            else:
                seg, kind = scrub_segment(comment_part)
                if seg != comment_part:
                    new_comment = seg

        new_code = None
        if suffix == ".dart" and rel.replace("\\", "/").startswith("app/test/") and code_part:
            scrubbed, touched = scrub_dart_string_literals(code_part)
            if touched:
                new_code = scrubbed

        # 检测-only：清洗规则覆盖不到的闭源产物标识/路径，行级检出交人工
        # 处置（--check 计入失败；清洗模式只报不改）。先于清洗判定且不受
        # 其影响——同一行既有可清洗词又有检测项时两类都报，否则单遍
        # --check 会把它归为普通清洗项而漏报检测项。
        for pat, dkind in DETECT_ONLY:
            if pat.search(body):
                hits.append(Hit(rel, ln, body, "检测-only：" + dkind))
                break
        if new_comment is None and new_code is None:
            continue
        changed = True
        merged = (new_code if new_code is not None else code_part) + \
                 (new_comment if new_comment is not None else comment_part)
        hits.append(Hit(rel, ln, body, kind or "测试展示串"))
        if not check_only:
            stripped = re.sub(r"^(?:/+|#|\*+|<!--|-->)", "", merged).strip()
            droppable = (
                not in_block and "<!--" not in merged and "-->" not in merged
                and not stripped.startswith("*/") and EMPTY_BODY.match(stripped or "")
            )
            if droppable:
                dropped.add(ln - 1)
            else:
                lines[ln - 1] = merged + eol

    if changed and not check_only:
        out = [l for i, l in enumerate(lines) if i not in dropped]
        path.write_bytes("".join(out).encode("utf-8"))
    return changed


SKIP_DIRS = {".git", ".dart_tool", "build", ".gradle", ".kotlin", ".idea",
             "node_modules"}


def run(root: str, check_only: bool) -> list[Hit]:
    rootp = Path(root)
    hits: list[Hit] = []
    exts = SLASH_EXT | HASH_EXT | XML_EXT
    for p in sorted(rootp.rglob("*")):
        if not p.is_file():
            continue
        if any(part in SKIP_DIRS for part in p.parts):
            continue
        if p.suffix.lower() in exts:
            process_file(p, str(p.relative_to(rootp)).replace("\\", "/"), check_only, hits)
    return hits


def main() -> int:
    # Windows 控制台/管道默认代码页不是 UTF-8：清单含 ↔ 等字符时会抛
    # 编码错误中断检查。统一按 UTF-8 输出，无法编码的字符替换而不报错。
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description="公开树内部引用清洗/检查")
    ap.add_argument("root", help="导出树根目录")
    ap.add_argument("--check", action="store_true", help="只检查不修改，残留退出码 1")
    ap.add_argument("--report", help="替换/命中清单落盘路径")
    args = ap.parse_args()

    hits = run(args.root, args.check)
    status = "FAIL" if (args.check and hits) else "OK"
    print(f"[hygiene] {'检查' if args.check else '清洗'}完成：{len(hits)} 处"
          f"{'残留' if args.check else '清洗'}（{status}）")
    for h in hits[:400]:
        print(f"  {h.path}:{h.line} [{h.kind}]  {h.before.strip()[:140]}")
    if len(hits) > 400:
        print(f"  …另有 {len(hits) - 400} 处")
    if args.report:
        with open(args.report, "w", encoding="utf-8", newline="\n") as fh:
            for h in hits:
                fh.write(f"{h.path}:{h.line} [{h.kind}]\n  {h.before.strip()}\n")
        print(f"[hygiene] 清单已写入 {args.report}")
    return 1 if (args.check and hits) else 0


if __name__ == "__main__":
    sys.exit(main())
