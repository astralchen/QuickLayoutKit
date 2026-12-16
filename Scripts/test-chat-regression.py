#!/usr/bin/env python3
"""串行验证 Demo 默认数据库路径，逐项核对独立账号标记。仅用于独立模拟器。"""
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


def results(bundle, log):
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
    return {"devices": tree["devices"], "database": True, "tests": rows, "issues": issues}


def summary(available, reports):
    """按传入的执行顺序汇总固定清单，不把跨设备抽测当作补跑或整体通过。"""
    timeline = {name: [] for name in available}
    sources = []
    errors = []
    for index, path in enumerate(reports, 1):
        data = json.loads(path.read_text())
        if data.get("database") is not True or len(data["devices"]) != 1:
            sys.exit(f"仅接受单台模拟器数据库入口报告 {path}")
        device = data["devices"][0]
        if device["platform"] != "iOS Simulator":
            sys.exit(f"不能将其他平台计入模拟器结果 {path}")
        sources.append(f"| {index} | {path.parent.name}/{path.stem} | {device['modelName']} | {device['osVersion']} |")
        if not data["tests"] or data["issues"]:
            errors.append(f"第 {index} 组缺少用例或存在宿主问题 {data['issues']}")
        for name, row in data["tests"].items():
            if name not in timeline:
                sys.exit(f"清单外用例 {name} 请单独记录")
            status = {"Passed": "通过", "Failed": "失败", "Skipped": "跳过"}.get(row["result"], "未确认")
            if not row["marker"]:
                status += "（无入口标记）"
            if group(name) == "pad" and not device["modelName"].startswith("iPad"):
                status += "（非 iPad）"
            timeline[name].append((index, status))

    first = sum(1 for runs in timeline.values() if runs and runs[0][1] == "通过")
    final = sum(1 for runs in timeline.values() if runs and runs[-1][1] == "通过")
    print("# P2-G 聊天 UI 逐项回归\n")
    print(f"共 {len(available)} 项。首轮通过 {first} 项，按每项最后一次执行通过 {final} 项。"
          "仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。\n")
    print("本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见"
          "[实施记录](ChatDatabaseAndIMImplementation.md#p2-g--完整聊天功能与交互回归)。\n")
    print("| 组号 | 结果组 | 模拟器 | 系统 |")
    print("|---:|---|---|---|")
    print("\n".join(sources))
    print("\n| 测试类 | 方法 | 执行组及结果 |")
    print("|---|---|---|")
    for name, runs in timeline.items():
        suite, method = name.split("/")
        history = " → ".join(f"{index} {status}" for index, status in runs)
        print(f"| {suite} | {method} | {history or '未执行'} |")
    for error in errors:
        print(f"\n{error}")
    return int(bool(errors) or final != len(available))


def main():
    groups = {}
    available = inventory()
    for name in available:
        groups.setdefault(group(name), []).append(name)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--summary", type=Path, nargs="+", help="依次传入首轮和补测 JSON，输出逐项 Markdown")
    parser.add_argument("--run", type=Path, help="Demo build-for-testing 生成的 xctestrun")
    parser.add_argument("--device", help="模拟器 UDID")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--group", choices=groups, action="append")
    parser.add_argument("--test", action="append", help="单独复测，格式为 测试类/方法名")
    parser.add_argument("--allow-save", action="store_true", help="允许向专用模拟器相册保存实况和 GIF")
    args = parser.parse_args()
    if args.summary:
        if args.list or args.run or args.device or args.output or args.group or args.test or args.allow_save:
            parser.error("--summary 只读取已有报告，请单独调用")
        if len(set(path.resolve() for path in args.summary)) != len(args.summary):
            parser.error("同一份报告不能重复汇总")
        return summary(available, args.summary)
    if args.list:
        for key, names in sorted(groups.items()):
            print(key, len(names))
        return
    if not (args.run and args.run.is_file() and args.device and args.output and (args.group or args.test)):
        parser.error("请指定 --run、--device、--output 及 --group 或 --test")
    selections = {key: groups[key] for key in args.group or []}
    if args.test:
        selections["extra"] = args.test
    requested = [name for names in selections.values() for name in names]
    if len(requested) != len(set(requested)) or set(requested) - set(available):
        parser.error("请选择清单内的方法，且不要重复选择")
    if any(name.endswith("/" + SAVE) for names in selections.values() for name in names) and not args.allow_save:
        parser.error("保存样例需指定 --allow-save")
    args.output.mkdir(parents=True, exist_ok=False)
    failed = False
    for key, names in selections.items():
        target = args.output / key
        env = dict(os.environ, TEST_RUNNER_CHAT_MENU_PHOTOS_WRITE=str(int(args.allow_save)))
        log, bundle = target.with_suffix(".log"), target.with_suffix(".xcresult")
        command = ["xcodebuild", "-xctestrun", args.run, "-destination",
                   f"platform=iOS Simulator,id={args.device}", "-parallel-testing-enabled", "NO",
                   "-collect-test-diagnostics", "never", "-resultBundlePath", bundle,
                   *["-only-testing:DemoUITests/" + name for name in names], "test-without-building"]
        print(target, len(names), flush=True)
        with log.open("x") as output:
            code = subprocess.run(command, stdout=output, stderr=subprocess.STDOUT, env=env).returncode
        report = results(bundle, log)
        target.with_suffix(".json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
        tests = report["tests"]
        errors = set(names) ^ tests.keys()
        errors.update(name for name, row in tests.items()
                      if row["result"] != "Passed" or not row["marker"])
        print("结果数", len(tests), "需核查", sorted(errors), "宿主异常", report["issues"], flush=True)
        failed |= bool(code or errors or report["issues"])
        if not tests:
            return 1
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
