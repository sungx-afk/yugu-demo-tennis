#!/usr/bin/env bash
# 为 YuguAI.xcodeproj 注入七牛官方 iOS SDK（qiniu/objc-sdk）的 SwiftPM 依赖。
# 厂商整包覆盖后执行本脚本即可恢复依赖；CI 构建前也会自动执行。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PBX="$ROOT/YuguAI-App/YuguAI.xcodeproj/project.pbxproj"

python3 - "$PBX" <<'PY'
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()

if 'XCRemoteSwiftPackageReference "objc-sdk"' in text:
    print("Qiniu SwiftPM dependency already present")
    sys.exit(0)

PKG = "D1A5B7C20000000000000001"
PROD = "D1A5B7C20000000000000002"
BUILD = "D1A5B7C20000000000000003"
TARGET_DEP = "D1A5B7C20000000000000004"

def replace_once(old, new):
    global text
    assert text.count(old) == 1, f"expected 1 occurrence of {old!r}, got {text.count(old)}"
    text = text.replace(old, new, 1)

replace_once(
    "/* Begin PBXBuildFile section */\n",
    "/* Begin PBXBuildFile section */\n"
    f"\t\t{BUILD} /* Qiniu in Frameworks */ = {{isa = PBXBuildFile; productRef = {PROD} /* Qiniu */; }};\n",
)

replace_once(
    "\t\t\t\t9A2C1164307DDA8F23E76D0B /* YuguAIKit.xcframework in Frameworks */,\n",
    "\t\t\t\t9A2C1164307DDA8F23E76D0B /* YuguAIKit.xcframework in Frameworks */,\n"
    f"\t\t\t\t{BUILD} /* Qiniu in Frameworks */,\n",
)

replace_once(
    "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n",
    "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n"
    f"\t\t\t\t{TARGET_DEP} /* XCSwiftPackageProductDependency \"Qiniu\" */,\n"
    "\t\t\t);\n",
)

replace_once(
    "\t\t\tpackageProductDependencies = (\n\t\t\t);\n",
    "\t\t\tpackageProductDependencies = (\n"
    f"\t\t\t\t{PROD} /* Qiniu */,\n"
    "\t\t\t);\n",
)

replace_once(
    "\t\t\t\tLastUpgradeCheck = 1430;\n",
    "\t\t\t\tLastUpgradeCheck = 1430;\n"
    "\t\t\t\tpackageReferences = (\n"
    f"\t\t\t\t\t{PKG} /* XCRemoteSwiftPackageReference \"objc-sdk\" */,\n"
    "\t\t\t\t);\n",
)

replace_once(
    "\t};\n\trootObject = ",
    f"/* Begin PBXTargetDependency section */\n"
    f"\t\t{TARGET_DEP} /* XCSwiftPackageProductDependency \"Qiniu\" */ = {{\n"
    f"\t\t\tisa = PBXTargetDependency;\n"
    f"\t\t\tproductRef = {PROD} /* Qiniu */;\n"
    f"\t\t}};\n"
    f"/* End PBXTargetDependency section */\n\n"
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
    f"\t}};\n\trootObject = ",
)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
print("Injected Qiniu SwiftPM dependency into", path)
PY
