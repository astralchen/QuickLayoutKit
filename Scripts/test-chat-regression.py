#!/usr/bin/env python3
"""用相同的 Demo Debug 测试包串行对照两种入口。仅用于独立模拟器。"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
PAD = {"testChatDraftAcrossSystemWindowResize", "testLandscapeComposerFollowsBottomPhotoPicker"}
SAVE = "testSaveCurrentLivePhotoAndGIFToPhotos"
MARKER = "聊天回归使用数据库入口"


def inventory():
    # 对照 scheme、Swift 扩展和原清单，避免重命名或新增方法后静默漏测。
    scheme = ROOT / "Demo/Demo.xcodeproj/xcshareddata/xcschemes/ChatRegression.xcscheme"
    selected = {test.attrib["Identifier"].removesuffix("()")
                for test in ET.parse(scheme).iterfind(".//SelectedTests/Test")}
    expected = re.findall(r"^\| (\w+UITests) \| (test\w+) \|",
                          (ROOT / "Docs/ChatRegressionP0Results.md").read_text(), re.M)
    found = set()
    for source in (ROOT / "Demo/DemoUITests").glob("*.swift"):
        owner = None
        for line in source.read_text().splitlines():
            declaration = re.search(r"^(?:final )?(?:class|extension) (\w+)", line)
            if declaration:
                owner = declaration[1]
            method = re.search(r"\bfunc (test\w+)\(\)", line)
            if method and owner:
                name = f"{owner}/{method[1]}"
                if owner in selected or name in selected:
                    found.add(name)
    names = [f"{suite}/{method}" for suite, method in expected]
    if not names or len(names) != len(set(names)) or set(names) != found:
        sys.exit(f"请核对 P0、源码与 scheme 的方法差异 {sorted(set(names) ^ found)}")
    return names


def group(name):
    suite, method = name.split("/")
    if method in PAD:
        return "pad"
    if method == SAVE:
        return "save"
    if method.startswith("testNativeURLPaste") or method == "testFirstCompactAlexPresentation":
        return "smoke"
    if suite == "ChatAttachmentPreviewUITests":
        return "preview"
    if suite == "ChatMessageMenuUITests":
        return "menu"
    return "chat"


def results(bundle, log, database):
    tree = json.loads(subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle]))
    # 每个方法单独检查标记。其他方法打印的标记不能作为该方法进入数据库的证据。
    active = None
    marked = set()
    for line in log.read_text(errors="replace").splitlines():
        match = re.match(r"Test Case '-\[DemoUITests\.(\w+) (\w+)\]' (\w+)", line)
        if match:
            active = f"{match[1]}/{match[2]}" if match[3] == "started" else None
        if active and MARKER in line:
            marked.add(active)

    def cases(node):
        if node.get("nodeType") == "Test Case":
            yield node["nodeIdentifier"].removesuffix("()"), node["result"]
        for child in node.get("children", []):
            yield from cases(child)

    rows, issues = {}, []
    for root in tree["testNodes"]:
        for name, status in cases(root):
            # Xcode 会把宿主安装或启动错误也写成 Test Case，不能计作已运行的方法。
            if not re.fullmatch(r"\w+/test\w+", name):
                issues.append(name)
                continue
            if name in rows:
                sys.exit(f"同一结果包含重复方法 {name}")
            rows[name] = {"result": status, "marker": name in marked}
    return {"devices": tree["devices"], "database": database, "tests": rows, "issues": issues}


def main():
    groups = {}
    for name in inventory():
        groups.setdefault(group(name), []).append(name)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--run", type=Path, help="Demo build-for-testing 生成的 xctestrun")
    parser.add_argument("--device", help="模拟器 UDID")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--entry", choices=["original", "database", "both"], default="both")
    parser.add_argument("--group", choices=groups, action="append")
    parser.add_argument("--test", action="append", help="单独复测，格式为 测试类/方法名")
    parser.add_argument("--allow-save", action="store_true", help="允许向专用模拟器相册保存实况和 GIF")
    args = parser.parse_args()
    if args.list:
        for key, names in sorted(groups.items()):
            print(key, len(names))
        return
    if not (args.run and args.run.is_file() and args.device and args.output and (args.group or args.test)):
        parser.error("请指定 --run、--device、--output 及 --group 或 --test")
    selections = {key: groups[key] for key in args.group or []}
    if args.test:
        selections["extra"] = args.test
    if any(name.endswith("/" + SAVE) for names in selections.values() for name in names) and not args.allow_save:
        parser.error("保存样例需指定 --allow-save")
    args.output.mkdir(parents=True, exist_ok=False)
    failed = False
    for key, names in selections.items():
        for entry in (["original", "database"] if args.entry == "both" else [args.entry]):
            target = args.output / f"{key}-{entry}"
            database = entry == "database"
            env = dict(os.environ, TEST_RUNNER_CHAT_REGRESSION_DATABASE=str(int(database)),
                       TEST_RUNNER_CHAT_MENU_PHOTOS_WRITE=str(int(args.allow_save)))
            log, bundle = target.with_suffix(".log"), target.with_suffix(".xcresult")
            command = ["xcodebuild", "-xctestrun", args.run, "-destination",
                       f"platform=iOS Simulator,id={args.device}", "-parallel-testing-enabled", "NO",
                       "-collect-test-diagnostics", "never", "-resultBundlePath", bundle,
                       *["-only-testing:DemoUITests/" + name for name in names], "test-without-building"]
            print(target, len(names), flush=True)
            with log.open("x") as output:
                code = subprocess.run(command, stdout=output, stderr=subprocess.STDOUT, env=env).returncode
            report = results(bundle, log, database)
            target.with_suffix(".json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
            tests = report["tests"]
            errors = set(names) ^ tests.keys()
            errors.update(name for name, row in tests.items()
                          if row["result"] != "Passed" or row["marker"] != database)
            print("结果数", len(tests), "需核查", sorted(errors), "宿主异常", report["issues"], flush=True)
            failed |= bool(code or errors or report["issues"])
            if not tests:
                return 1
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
