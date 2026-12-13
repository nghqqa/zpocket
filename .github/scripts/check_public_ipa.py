#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""公开 IPA 发布前五断言。

iOS 版以**未签名 IPA** 分发，由用户用自己的 Apple ID 签名后安装——上传
Release 前（或构建工作流产出后）对每个 IPA 做断言，任一失败退出非零：
  1. 命名与结构：zcode-pocket-<版本>-ios-unsigned.ipa；包内恰为
     Payload/Runner.app（侧载工具认这个布局）；文件名里的版本 = Info.plist
     版本；
  2. 身份与版本：Bundle ID、纯 SemVer、build 码 YYYYMMDDNN（与 Android
     包同一套 build 码，无 ABI 偏移）、真机平台（iPhoneOS，不是模拟器）、
     最低系统、仅 iPhone；
  3. 架构：主程序与 App.framework / Flutter.framework 都是 arm64 真机切片
     （x86_64 = 模拟器包或构建参数错误，真机装不上）；
  4. 未签名：不含 embedded.mobileprovision（描述文件在场 = 已被某个账号
     签过，用户侧载工具重签会失败或带着别人的 App ID）；
  5. 零携带：条目名无 huawei/hms/agconnect；Dart 快照无 zp-voice-hms:(true|1)
     （iOS 从不编译华为语音引擎，开关必须是关的）。

纯 Python（zip + plistlib + Mach-O 头解析），Windows/Linux/macOS 都能跑
且不需要任何 SDK——公开仓库的 Release verify 在 ubuntu runner 上用同一份
脚本独立复验。

用法（私有库路径；公开库中同一文件位于 .github/scripts/check_public_ipa.py，
由工作流调用）：
  python tools/check_public_ipa.py <ipa> [<ipa> ...]
      [--expect-version 1.1.0] [--expect-build 2026120402]
      [--fingerprint-out <文件>]

--expect-*：防"验错了包"（拿旧版 IPA 来过检）。--fingerprint-out：全部
通过后写 key=value 指纹清单（版本/build/大小/SHA-256），供 Release 留档与
安装后核对。
"""
import argparse
import datetime
import hashlib
import os
import plistlib
import re
import struct
import sys
import zipfile

BUNDLE_ID = "dev.zcodeapp.zcodePocket"
APP_DIR = "Payload/Runner.app"
ASSET_NAME_RE = re.compile(r"zcode-pocket-(\d+\.\d+\.\d+)-ios-unsigned\.ipa")
SEMVER_RE = re.compile(r"\d+\.\d+\.\d+")
MINIMUM_IOS = (15, 0)

MH_MAGIC = 0xFEEDFACE
MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF
CPU_NAMES = {
    0x0100000C: "arm64",
    0x01000007: "x86_64",
    0x0000000C: "arm",
    0x00000007: "x86",
}
DEVICE_ARCH = "arm64"


def macho_archs(data: bytes) -> list[str]:
    """读 Mach-O 头（含 fat 双架构包装），返回架构名列表。"""
    if len(data) < 8:
        raise ValueError("文件过短，不是 Mach-O")
    magic_be = struct.unpack(">I", data[:4])[0]
    if magic_be in (FAT_MAGIC, FAT_MAGIC_64):
        count = struct.unpack(">I", data[4:8])[0]
        stride = 20 if magic_be == FAT_MAGIC else 32
        archs = []
        for i in range(count):
            off = 8 + i * stride
            if off + 4 > len(data):
                raise ValueError("fat 头截断")
            cputype = struct.unpack(">I", data[off:off + 4])[0]
            archs.append(CPU_NAMES.get(cputype, hex(cputype)))
        return archs
    magic_le = struct.unpack("<I", data[:4])[0]
    if magic_le in (MH_MAGIC, MH_MAGIC_64):
        cputype = struct.unpack("<I", data[4:8])[0]
        return [CPU_NAMES.get(cputype, hex(cputype))]
    raise ValueError("不是 Mach-O 文件")


def valid_build_code(code: str) -> bool:
    """YYYYMMDDNN：日期合法 + 当日序号 01–99（版本纪律的 build 码形态）。"""
    if not re.fullmatch(r"\d{10}", code):
        return False
    try:
        datetime.date(int(code[:4]), int(code[4:6]), int(code[6:8]))
    except ValueError:
        return False
    return 1 <= int(code[8:]) <= 99


def parse_version_tuple(text: str) -> tuple[int, ...]:
    try:
        return tuple(int(part) for part in text.split("."))
    except ValueError:
        return ()


class Report:
    def __init__(self) -> None:
        self.ok = True

    def passed(self, tag: str, message: str) -> None:
        print(f"  [{tag}] ✓ {message}")

    def failed(self, tag: str, message: str) -> None:
        print(f"  [{tag}] ✗ {message}")
        self.ok = False


def check_ipa(path: str, expect_version: str, expect_build: str) -> tuple[bool, dict]:
    """跑五断言。返回 (全过?, 指纹字典)。"""
    base = os.path.basename(path)
    print(f"[check-public-ipa] {base}")
    report = Report()
    fingerprint: dict = {"ipa": base}
    name_version = ""

    match = ASSET_NAME_RE.fullmatch(base)
    if not match:
        report.failed("1命名", f"{base} 不符 zcode-pocket-<版本>-ios-unsigned.ipa"
                                "（先改名再跑本检查）")
    else:
        name_version = match.group(1)
        report.passed("1命名", base)

    try:
        archive = zipfile.ZipFile(path)
    except (OSError, zipfile.BadZipFile) as exc:
        report.failed("1结构", f"打不开（不是合法 zip/ipa）：{exc}")
        return False, fingerprint

    with archive:
        names = [n for n in archive.namelist() if not n.endswith("/")]
        tops = {n.split("/", 1)[0] for n in names}
        if tops != {"Payload"} or f"{APP_DIR}/Info.plist" not in names:
            report.failed("1结构", f"包内须恰为 Payload/Runner.app（实得顶层 {sorted(tops)}）")
        else:
            report.passed("1结构", "Payload/Runner.app")

        info: dict = {}
        try:
            info = plistlib.loads(archive.read(f"{APP_DIR}/Info.plist"))
        except (KeyError, plistlib.InvalidFileException, ValueError) as exc:
            report.failed("2身份", f"读不到 Info.plist：{exc}")

        if info:
            version = str(info.get("CFBundleShortVersionString", ""))
            build = str(info.get("CFBundleVersion", ""))
            bundle_id = str(info.get("CFBundleIdentifier", ""))
            fingerprint.update(version=version, build=build, bundleId=bundle_id)

            if bundle_id != BUNDLE_ID:
                report.failed("2身份", f"Bundle ID {bundle_id} ≠ {BUNDLE_ID}")
            elif not SEMVER_RE.fullmatch(version):
                report.failed("2身份", f"版本 {version} 不是纯 MAJOR.MINOR.PATCH")
            elif not valid_build_code(build):
                report.failed("2身份", f"build 码 {build} 不是 YYYYMMDDNN（日期合法+序号 01–99）")
            elif name_version and name_version != version:
                report.failed("2身份", f"文件名版本 {name_version} ≠ Info.plist 版本 {version}")
            else:
                report.passed("2身份", f"{bundle_id} {version} (build={build})")

            if expect_version and version != expect_version:
                report.failed("2版本", f"版本 {version} ≠ 期望 {expect_version}（验错了包？）")
            if expect_build and build != expect_build:
                report.failed("2版本", f"build 码 {build} ≠ 期望 {expect_build}（验错了包？）")

            platforms = info.get("CFBundleSupportedPlatforms", [])
            platform_name = str(info.get("DTPlatformName", ""))
            if platforms != ["iPhoneOS"] or platform_name != "iphoneos":
                report.failed("2平台", f"须为真机包（CFBundleSupportedPlatforms={platforms}，"
                                        f"DTPlatformName={platform_name!r}），不是 iPhoneOS 真机构建")
            else:
                report.passed("2平台", "iPhoneOS 真机构建")

            minimum = parse_version_tuple(str(info.get("MinimumOSVersion", "")))
            if not minimum or minimum[:2] < MINIMUM_IOS:
                report.failed("2系统", f"MinimumOSVersion={info.get('MinimumOSVersion')!r} "
                                        f"低于 {MINIMUM_IOS[0]}.{MINIMUM_IOS[1]} 或缺失")
            else:
                report.passed("2系统", f"最低 iOS {info.get('MinimumOSVersion')}")

            families = info.get("UIDeviceFamily", [])
            if families != [1]:
                report.failed("2设备族", f"UIDeviceFamily={families}（仅 iPhone 应为 [1]）")
            else:
                report.passed("2设备族", "仅 iPhone")

        # 3 架构：主程序 + Dart 快照 + 引擎，三者都必须是 arm64 真机切片。
        binaries = [
            ("主程序", f"{APP_DIR}/{info.get('CFBundleExecutable', 'Runner')}" if info else f"{APP_DIR}/Runner"),
            ("App.framework", f"{APP_DIR}/Frameworks/App.framework/App"),
            ("Flutter.framework", f"{APP_DIR}/Frameworks/Flutter.framework/Flutter"),
        ]
        for label, member in binaries:
            if member not in names:
                report.failed("3架构", f"{label} 缺失：{member}")
                continue
            try:
                archs = macho_archs(archive.read(member))
            except (ValueError, struct.error) as exc:
                report.failed("3架构", f"{label} 不是 Mach-O：{exc}")
                continue
            if archs != [DEVICE_ARCH]:
                report.failed("3架构", f"{label} 架构 {archs} ≠ [{DEVICE_ARCH}]"
                                        "（模拟器包或构建参数错误，真机装不上）")
            else:
                report.passed("3架构", f"{label} arm64")

        # 4 未签名
        signed = [n for n in names if n.endswith("embedded.mobileprovision")]
        if signed:
            report.failed("4未签名", f"含描述文件 {signed[:3]}（已被某账号签名；用户侧载工具重签会失败）")
        else:
            report.passed("4未签名", "无 embedded.mobileprovision")

        # 5 零携带
        bad_entries = []
        for name in names:
            low = name.lower()
            if "huawei" in low or "/hms" in low or low.startswith("hms") or "agconnect" in low:
                bad_entries.append(name)
        if bad_entries:
            report.failed("5零携带", f"条目名命中 {bad_entries[:5]}")
        else:
            report.passed("5零携带", "huawei/hms/agconnect 条目名零命中")
        app_bin = f"{APP_DIR}/Frameworks/App.framework/App"
        if app_bin in names:
            snapshot = archive.read(app_bin)
            if re.search(rb"zp-voice-hms:(true|1)", snapshot):
                report.failed("5零携带", "Dart 快照命中 zp-voice-hms:(true|1)——iOS 版该开关必须是关的")
            else:
                report.passed("5零携带", "无 zp-voice-hms:(true|1)")

    with open(path, "rb") as handle:
        digest = hashlib.sha256()
        size = 0
        while True:
            chunk = handle.read(1 << 20)
            if not chunk:
                break
            size += len(chunk)
            digest.update(chunk)
    fingerprint.update(size=str(size), sha256=digest.hexdigest())
    return report.ok, fingerprint


def write_fingerprint(path: str, fingerprint: dict) -> None:
    order = ["ipa", "version", "build", "bundleId", "size", "sha256"]
    lines = [f"{key}={fingerprint[key]}" for key in order if key in fingerprint]
    lines.append("checks=passed")
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")


def main() -> None:
    # Windows GBK 控制台打不出 ✓/✗
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description="公开 IPA 发布前五断言")
    parser.add_argument("ipas", nargs="+")
    parser.add_argument("--expect-version", default="")
    parser.add_argument("--expect-build", default="")
    parser.add_argument("--fingerprint-out", default="")
    args = parser.parse_args()

    all_ok = True
    fingerprints = []
    for ipa in args.ipas:
        if not os.path.isfile(ipa):
            print(f"[check-public-ipa] ✗ 不存在：{ipa}", file=sys.stderr)
            all_ok = False
            continue
        ok, fingerprint = check_ipa(ipa, args.expect_version, args.expect_build)
        all_ok &= ok
        fingerprints.append(fingerprint)

    if not all_ok:
        print("[check-public-ipa] ✗ 存在失败断言——禁止上传/发布", file=sys.stderr)
        sys.exit(1)
    if args.fingerprint_out:
        if len(fingerprints) != 1:
            print("[check-public-ipa] ✗ --fingerprint-out 一次只接受一个 IPA", file=sys.stderr)
            sys.exit(1)
        write_fingerprint(args.fingerprint_out, fingerprints[0])
        print(f"[check-public-ipa] 指纹清单：{args.fingerprint_out}")
    print("[check-public-ipa] ✓ 全部通过")


if __name__ == "__main__":
    main()
