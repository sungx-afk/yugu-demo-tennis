#!/usr/bin/env bash
# 为 YuguAI.xcodeproj 注入七牛官方 iOS SDK（qiniu/objc-sdk）的 SwiftPM 依赖。
# 厂商整包覆盖后执行本脚本即可恢复依赖；CI 构建前也会自动执行。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PBX="$ROOT/YuguAI-App/YuguAI.xcodeproj/project.pbxproj"

python3 - "$PBX" <<'PY'
import re
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

already = 'XCRemoteSwiftPackageReference "objc-sdk"' in text

# QiniuSDK 的 Package.swift 未声明 libz / libresolv 链接，需在主 target 补齐。
if '"-lz"' not in text:
    text, n = re.subn(
        r"(\t\t\t\tMARKETING_VERSION = [^;]+;\n)",
        r"\1" + '\t\t\t\tOTHER_LDFLAGS = (\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"-lz",\n\t\t\t\t\t"-lresolv",\n\t\t\t\t);\n',
        text,
    )
    assert n >= 1, "could not locate target build configurations for OTHER_LDFLAGS"

if already:
    print("Qiniu SwiftPM dependency already present")
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    sys.exit(0)

PKG = "D1A5B7C20000000000000001"
PROD = "D1A5B7C20000000000000002"
BUILD = "D1A5B7C20000000000000003"
TARGET_DEP = "D1A5B7C20000000000000004"

def sub_once(pattern, repl):
    global text
    text, n = re.subn(pattern, repl, text, count=1)
    assert n == 1, f"expected 1 match for {pattern!r}, got {n}"

sub_once(
    r"(/\* Begin PBXBuildFile section \*/\n)",
    r"\1" + f"\t\t{BUILD} /* Qiniu in Frameworks */ = {{isa = PBXBuildFile; productRef = {PROD} /* Qiniu */; }};\n",
)

sub_once(
    r"(\t\t\tfiles = \(\n(?:\t\t\t\t[0-9A-F]{{24}} /\* [^*]* in Frameworks \*/,\n)+)(\t\t\t\);\n)",
    r"\1" + f"\t\t\t\t{BUILD} /* Qiniu in Frameworks */,\n" + r"\2",
)

sub_once(
    r"\t\t\tdependencies = \(\n\t\t\t\);\n",
    "\t\t\tdependencies = (\n"
    f"\t\t\t\t{TARGET_DEP} /* XCSwiftPackageProductDependency \"Qiniu\" */,\n"
    "\t\t\t);\n",
)

sub_once(
    r"\t\t\tpackageProductDependencies = \(\n\t\t\t\);\n",
    "\t\t\tpackageProductDependencies = (\n"
    f"\t\t\t\t{PROD} /* Qiniu */,\n"
    "\t\t\t);\n",
)

sub_once(
    r"(\t\t\tmainGroup = [0-9A-F]{24};\n)",
    r"\1" + "\t\t\tpackageReferences = (\n"
    f"\t\t\t\t{PKG} /* XCRemoteSwiftPackageReference \"objc-sdk\" */,\n"
    "\t\t\t);\n",
)

sub_once(
    r"(/\* Begin XCBuildConfiguration section \*/)",
    f"/* Begin PBXTargetDependency section */\n"
    f"\t\t{TARGET_DEP} /* XCSwiftPackageProductDependency \"Qiniu\" */ = {{\n"
    f"\t\t\tisa = PBXTargetDependency;\n"
    f"\t\t\tproductRef = {PROD} /* Qiniu */;\n"
    f"\t\t}};\n"
    f"/* End PBXTargetDependency section */\n\n"
    r"\1",
)

sub_once(
    r"(\t\};\n\trootObject = )",
    f"/* Begin XCRemoteSwiftPackageReference section */\n"
    f"\t\t{PKG} /* XCRemoteSwiftPackageReference \"objc-sdk\" */ = {{\n"
    f"\t\t\tisa = XCRemoteSwiftPackageReference;\n"
    f'\t\t\trepositoryURL = "https://github.com/qiniu/objc-sdk";\n'
    f"\t\t\trequirement = {{\n"
    f"\t\t\t\tkind = upToNextMajorVersion;\n"
    f"\t\t\t\tminimumVersion = 8.9.3;\n"
    f"\t\t\t}};\n"
    f"\t\t}};\n"
    f"/* End XCRemoteSwiftPackageReference section */\n\n"
    f"/* Begin XCSwiftPackageProductDependency section */\n"
    f"\t\t{PROD} /* Qiniu */ = {{\n"
    f"\t\t\tisa = XCSwiftPackageProductDependency;\n"
    f"\t\t\tpackage = {PKG} /* XCRemoteSwiftPackageReference \"objc-sdk\" */;\n"
    f"\t\t\tproductName = Qiniu;\n"
    f"\t\t}};\n"
    f"/* End XCSwiftPackageProductDependency section */\n"
    r"\1",
)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
print("Injected Qiniu SwiftPM dependency into", path)
PY
