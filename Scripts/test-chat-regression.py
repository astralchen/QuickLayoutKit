#!/usr/bin/env python3
"""串行验证 Demo 默认数据库路径，逐项核对独立账号标记。仅用于独立模拟器。"""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
PAD = {"testChatDraftAcrossSystemWindowResize", "testLandscapeComposerFollowsBottomPhotoPicker"}
SAVE = "testSaveCurrentLivePhotoAndGIFToPhotos"
MARKER = "聊天回归使用数据库入口"
ANIMATION_WAIT = "App animations complete notification not received"
EVENT_LOOP_WAIT = "App event loop idle notification not received"
SUMMARY_SECTIONS = {
    "P2-G": "p2-g--完整聊天功能与交互回归",
    "P2-H3": "h3--同一版本完整聊天-ui-和设备适配回归",
    "P2-H7": "h7--版本冻结及验收结论",
    "P2-H8": "h8--合并前完整验收",
    "P2-H9": "h9--菜单与语音播放稳定性",
    "P2-H11": "h11--合并前稳定性复核",
    "P2-H15": "h15--合并前最终验收",
    "P2-H16": "h16--demo-依赖更新与回归",
    "P2-H17": "h17--同步主分支",
    "P3-H": "p3-h4--完整手机与平板交互回归",
    "P3-I": "p3-i4--完整构建与模拟器回归",
    "P3-J": "p3-j6--完整回归与合并前复核",
    "P3-L": "p3-l4--合并后完整交互回归",
    "P3-M": "p3-m6--完整交互回归与-release-复核",
    "P3-O": "p3-o5--完整回归与-release-构建",
}

# H17 将固定视频草稿与系统相册选取拆成独立用例。旧报告保留当时的 101 项。
PICKER_VIDEO = "ChatAttachmentPreviewUITests/testLandscapeVideoDraftFromSystemPicker"


def inventory(stage=None):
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
    if stage in (None, "P2-H17", "P3-H", "P3-I", "P3-J", "P3-L", "P3-M", "P3-O"):
        names.append(PICKER_VIDEO)
    else:
        found.discard(PICKER_VIDEO)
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


def ui_events(output):
    """只对同一方法内相邻的 XCTest 计时记录求差，不将日志间隔算作应用动画时长。"""
    # 每个方法单独检查标记。其他方法打印的标记不能作为该方法进入数据库的证据。
    active = None
    marked = set()
    waits = {}
    details, loop_details = [], []
    gesture = idle = None
    for line in output.splitlines():
        match = re.match(r"Test Case '-\[DemoUITests\.(\w+) (\w+)\]' (\w+)", line)
        if match:
            active = f"{match[1]}/{match[2]}" if match[3] == "started" else None
            gesture = idle = None
        if active and MARKER in line:
            marked.add(active)
        event = re.match(r"^\s*t =\s*(\d+(?:\.\d+)?)s\s+(.+)", line)
        if active and event:
            # 仅记录手势类别，不复制文本、控件内容或账号信息。
            action = re.match(r"(Press|Tap|Swipe|Double tap|Drag)\b", event[2])
            if action:
                gesture = action[1]
        # 等待发生时菜单可能已经显示。按方法记录原始通知缺失次数，不改变断言或转场检查。
        if ANIMATION_WAIT in line or EVENT_LOOP_WAIT in line:
            key = active or "未定位到方法"
            # 事件循环与动画通知可能先后缺失，不复用同一段空闲等待时间。
            if ANIMATION_WAIT in line:
                waits[key] = waits.get(key, 0) + 1
            end = float(event[1]) if active and event else None
            start = idle if end is not None and idle is not None and end >= idle else None
            records = details if ANIMATION_WAIT in line else loop_details
            records.append({"method": key, "lastGesture": gesture, "idleStart": start,
                            "notification": end, "seconds": round(end - start, 2) if start is not None else None})
            idle = None
        elif active and event:
            idle = float(event[1]) if re.fullmatch(r"Wait for .+ to idle", event[2].strip()) else None
    return marked, waits, details, loop_details


def warning_counts(bundle):
    """仅按 Xcode 给出的文件归类，缺少位置时不猜测调用方。"""
    data = json.loads(subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", bundle]))
    warnings = data["runtimeWarnings"]
    if not isinstance(warnings, list) or not all(isinstance(item, dict) for item in warnings):
        raise ValueError("结果包的运行时警告列表格式异常")
    sources = {}
    for warning in warnings:
        if "priority inversions" in warning.get("message", ""):
            source = Path(warning.get("sourceURL") or "").name or "无文件定位"
            sources[source] = sources.get(source, 0) + 1
    return {"total": len(warnings), "priorityInversions": sources}


def results(bundle, log, host=False):
    tree = json.loads(subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle]))
    output = log.read_text(errors="replace")
    marked, waits, details, loop_details = ui_events(output)

    def cases(node):
        if node.get("nodeType") == "Test Case":
            yield node["nodeIdentifier"].removesuffix("()"), node["result"]
        for child in node.get("children", []):
            yield from cases(child)

    rows, issues = {}, []
    # 用例断言可能先于连接释放完成，SQLite 仍在使用文件时删除目录必须单独报错。
    if "vnode unlinked while in use" in output:
        issues.append("SQLite 检测到仍在使用的数据库文件被删除")
    # XCTest 断言通过时也检查 UIKit 的外观转场，避免短用例提前拆除测试窗口。
    transitions = output.count("Unbalanced calls to begin/end appearance transitions")
    if transitions:
        issues.append(f"UIKit 外观转场未配对，共 {transitions} 条")
    # 弹层可能在测试断言结束后才报告展示失败，按整份日志统计，避免误归到下一项。
    detached = sum("Attempt to present" in line and "whose view is not in the window hierarchy" in line
                   for line in output.splitlines())
    if detached:
        issues.append(f"UIKit 在页面尚未挂到窗口时尝试展示弹层，共 {detached} 条")
    for root in tree["testNodes"]:
        for name, status in cases(root):
            # Xcode 会把宿主安装或启动错误也写成 Test Case，不能计作已运行的方法。
            if host:
                name = name.split("(")[0]
            if not re.fullmatch(r"\w+/\w+" if host else r"\w+/test\w+", name):
                issues.append(name)
                continue
            if name in rows:
                issues.append(f"同一结果包含重复方法 {name}")
                continue
            rows[name] = {"result": status}
            if not host:
                rows[name]["marker"] = name in marked
    return {"devices": tree["devices"], "database": not host and NATIVE_CONTROLS.isdisjoint(rows),
            "tests": rows, "issues": issues, "animationWaits": waits, "animationWaitDetails": details,
            "eventLoopWaitDetails": loop_details}


def recorded_run(path):
    """从与 JSON 同名的原始日志核对构建入口。文件摘要在阶段开始和结束时另行校验。"""
    log = path.with_suffix(".log")
    if not log.is_file():
        sys.exit(f"缺少原始日志 {log}")
    with log.open(errors="replace") as source:
        for line in source:
            if " -xctestrun " not in line:
                continue
            try:
                parts = shlex.split(line)
                run = parts[parts.index("-xctestrun") + 1]
            except (ValueError, IndexError):
                break
            if Path(parts[0]).name == "xcodebuild" and "test-without-building" in parts and run.endswith(".xctestrun"):
                return Path(run)
            break
    sys.exit(f"无法核对测试入口 {log}")


def summary(available, reports, stage="P2-G"):
    """按传入的执行顺序汇总固定清单，不把跨设备抽测当作补跑或整体通过。"""
    # 只有 G 的历史报告跨构建。后续阶段的首轮和复测都必须来自同一份冻结清单。
    frozen = stage != "P2-G"
    if frozen and len({recorded_run(path) for path in reports}) != 1:
        sys.exit(f"{stage} 主清单需要使用同一份 xctestrun")
    timeline = {name: [] for name in available}
    sources = []
    errors = []
    # 金额组与主清单只共享原始换算用例。核对完整分组后再单列两个对照，不接受其他清单外方法。
    controls = set(profile_groups("money", {})["amount"]) if frozen else set()
    separate = []
    for index, path in enumerate(reports, 1):
        data = json.loads(path.read_text())
        if data.get("database") is not True or len(data["devices"]) != 1:
            sys.exit(f"仅接受单台模拟器数据库入口报告 {path}")
        device = data["devices"][0]
        if device["platform"] != "iOS Simulator":
            sys.exit(f"不能将其他平台计入模拟器结果 {path}")
        sources.append(f"| {index} | {path.parent.name}/{path.stem} | {device['modelName']} | {device['osVersion']} |")
        if not data["tests"] or data["issues"] or data.get("missing") or data.get("unexpected"):
            errors.append(f"第 {index} 组缺少用例或存在宿主问题 {data['issues']}")
        elif data.get("exitCode") and all(row["result"] == "Passed" for row in data["tests"].values()):
            errors.append(f"第 {index} 组命令异常退出")
        comparison = controls and set(data["tests"]) == controls
        if comparison:
            separate.append(str(index))
        for name, row in data["tests"].items():
            if comparison and name.startswith(MONEY):
                continue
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
    print(f"# {stage} 聊天 UI 逐项回归\n")
    print(f"共 {len(available)} 项。首轮通过 {first} 项，按每项最后一次执行通过 {final} 项。"
          "仅计入具备数据库入口标记的通过结果，未执行项保留在原清单中。组号按汇总参数排列。\n")
    section = SUMMARY_SECTIONS[stage]
    print("本表仅统计传入的主清单结果。跨设备补测、金额换算差异和各组构建版本见"
          f"[实施记录](ChatDatabaseAndIMImplementation.md#{section})。\n")
    if separate:
        print(f"第 {'、'.join(separate)} 组的两个独立金额对照另见实施记录，主清单仅统计原始换算用例。\n")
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


PROFILES = ("smoke", "core", "ui", "recovery", "performance", "host", "full", "money", "detection",
            "menu-timing", "money-timing", "menu-waits")
CORE = {"ChatDatabaseTests", "ChatAccountTests", "ChatServiceTests", "ChatProviderContractTests",
        "ChatReconnectTests", "ChatSynchronizationTests", "ChatReceiptTests", "ChatRemoteMediaTests", "ChatAdapterTests",
        "ChatTimelineTests", "ChatTransferTests", "ChatStoredDraftTests", "ChatTextDetectionTests"}
RECOVERY = {"ChatDatabaseTests", "ChatAccountTests", "ChatRecoveryTests", "ChatMediaRecoveryTests",
            "ChatStoredDraftTests", "ChatStoredInteractionTests", "ChatBootstrapTests",
            "ChatMessageDeletionTests", "ChatSearchIndexTests", "ChatTransferTests"}
MONEY = "ChatMoneyComparisonUITests/"
NATIVE = MONEY + "testNativeTextView"
NATIVE_PHONE = "ChatPhoneComparisonUITests/testNativeTextView"
NATIVE_BRIEF = MONEY + "testNativeBriefPress"
NATIVE_CONTROLS = {NATIVE, NATIVE_PHONE, NATIVE_BRIEF}


# 迁入套件仍参加原回归分组。测试标识的目标部分按实际归属生成。
MIGRATION_ROOT = ROOT / "Packages/ChatKit/Tests/MigrationTests"


def host_inventory():
    """按声明所属类型合并扩展。参数化测试按方法核对，参数行不重复计数。"""
    methods = set()
    root = ROOT / "Demo/DemoTests"
    # 真实语音、独立场景和百万行 Release 基准需要各自的设备或构建入口。
    separate = {"ChatAudioRecognitionIntegrationTests", "ChatSceneTests", "ChatScaleTests"}
    for file in sorted([*root.glob("*.swift"), *MIGRATION_ROOT.glob("*.swift")]):
        if not file.stem.startswith(("Chat", "ConversationDirectoryTests", "ApplicationTests+Chat")):
            continue
        suite = None
        pending = False
        for line in file.read_text().splitlines():
            declaration = re.match(r"^(?:final )?(?:class|struct|extension) (\w+Tests)\b", line)
            if declaration:
                suite = declaration[1]
                pending = False
            if not suite or suite in separate:
                continue
            if re.match(r"^\s*(?:@\w+\s+)*@Test\b", line):
                pending = True
            method = re.match(r"^\s*(?:@[^/]*?\s+)?func (\w+)\(", line)
            if method and (pending or method[1].startswith("test")):
                name = f"{suite}/{method[1]}"
                if name in methods:
                    sys.exit(f"请核对重复的宿主用例 {name}")
                methods.add(name)
                pending = False
    return sorted(methods)


def profile_groups(profile, groups):
    """全量分为手机与平板两次调用，原生系统对照始终单列。"""
    if profile == "smoke":
        return {"smoke": groups["smoke"]}
    if profile == "menu-waits":
        # 电话与网址各覆盖一类长按菜单，系统原生电话对照独立运行。
        return {"menuWaits": ["ChatKeyboardUITests/testDetectedPhoneMenu",
                              "ChatMessageMenuUITests/testDetectedLinkLongPressUsesMessageMenu"],
                "nativePhone": [NATIVE_PHONE]}
    if profile == "detection":
        # 只从主清单选取已有识别交互。原生对照使用独立进程与报告，不计入数据库覆盖。
        detected = [name for key in ("chat", "menu") for name in groups[key] if "/testDetected" in name]
        return {"detection": detected, "nativePhone": [NATIVE_PHONE]}
    if profile == "money":
        return {"amount": ["ChatKeyboardUITests/testDetectedMoneyConversion",
                           MONEY + "testChatBubble", MONEY + "testAmountCopyAndDismissal"],
                "native": [NATIVE]}
    if profile == "money-timing":
        # 每个方法有独立断言，短时按压通过不能抵消原用例失败。只有聊天侧需要数据库入口。
        return {"chatMoney": [MONEY + "testChatBubble", MONEY + "testChatBriefPress"],
                "nativeMoney": [NATIVE, NATIVE_BRIEF]}
    if profile == "menu-timing":
        # 保留原用例作为首次操作的基线，连续操作与键盘草稿另计，不改主清单。
        return {"first": ["ChatKeyboardUITests/testDetectedMoneyConversion",
                          "ChatMessageMenuUITests/testTextCopyDeleteCancelAndSelection"],
                "repeated": [MONEY + "testAmountCopyAndDismissal",
                             "ChatMenuTimingUITests/testAmountMenuKeepsKeyboardDraft",
                             "ChatMenuTimingUITests/testRepeatedRichTextCopyAndPaste"]}
    result = {}
    if profile != "ui":
        suites = {"core": CORE, "recovery": RECOVERY, "performance": {"ChatDeepPagingTests"}}.get(profile)
        methods = host_inventory()
        if suites:
            missing = suites - {name.split("/")[0] for name in methods}
            if missing:
                sys.exit(f"宿主清单缺少测试类 {sorted(missing)}")
            methods = [name for name in methods if name.split("/")[0] in suites]
        result["host"] = methods
    if profile in ("ui", "full"):
        result.update({key: names for key, names in groups.items() if key != "pad"})
    return result


def check_device(udid, selections):
    """仅接受实际存在的 iOS 模拟器，避免整组运行后才发现运行时或机型错误。"""
    devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    for runtime, items in devices["devices"].items():
        version = re.search(r"\.iOS-(\d+)-", runtime)
        for device in items:
            if not version or device["udid"] != udid:
                continue
            if int(version[1]) < 26:
                sys.exit("聊天测试需要 iOS 26 或更新版本")
            pad = ".iPad-" in device["deviceTypeIdentifier"]
            for key, names in selections.items():
                if key != "host" and any((group(name) == "pad") != pad for name in names):
                    sys.exit("平板请单独使用 --group pad，手机版用例请使用 iPhone")
            print("模拟器", device["name"], runtime, device["state"], flush=True)
            subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True)
            return
    sys.exit("找不到指定的可用 iOS 模拟器")


def selectors(names, host):
    # 宿主整套按类运行，避免漏掉带参数的 Swift Testing 方法。共享类只选聊天扩展。
    if not host:
        return ["-only-testing:DemoUITests/" + name for name in names]
    targets = {name + "()" if name.startswith("ApplicationTests/") else name.split("/")[0] for name in names}
    migrated = {file.stem for file in MIGRATION_ROOT.glob("*Tests.swift")}
    return ["-only-testing:" + ("MigrationTests/" if name in migrated else "DemoTests/") + name
            for name in sorted(targets)]


def evaluate(report, names, udid, host):
    """按声明核对执行集合。跳过、宿主失败、设备错误、标记缺失均不能判定通过。"""
    rows = report["tests"]
    devices = report["devices"]
    if len(devices) != 1 or devices[0].get("deviceId") != udid or devices[0].get("platform") != "iOS Simulator":
        report["issues"].append("结果包与指定模拟器不符")
    report["missing"] = sorted(set(names) - rows.keys())
    report["unexpected"] = sorted(rows.keys() - set(names))
    report["unmarked"] = sorted(name for name, row in rows.items()
                                if not host and name not in NATIVE_CONTROLS and not row.get("marker"))
    report["passed"] = sum(row["result"] == "Passed" for row in rows.values())
    report["skipped"] = sum(row["result"] == "Skipped" for row in rows.values())
    report["failed"] = len(rows) - report["passed"] - report["skipped"]
    report["ok"] = bool(names and not report["exitCode"] and report["passed"] == len(rows)
                        and not any(report[k] for k in ("issues", "missing", "unexpected", "unmarked")))


def run_group(args, key, names):
    target = args.output / key
    host = key == "host"
    env = dict(os.environ, TEST_RUNNER_CHAT_MENU_PHOTOS_WRITE=str(int(args.allow_save)))
    if any(n.startswith("ChatDeepPagingTests/") for n in names):
        env["TEST_RUNNER_QLK_CHAT_SCALE"] = "1"
    env.pop("TEST_RUNNER_QLK_CHAT_PASTE_DEVICE", None)
    paste_count = sum(name.startswith(("ChatPasteTests/realWindowP", "ChatAudioCardUITests/testNativeURLPaste"))
                      for name in names)
    if paste_count and args.isolate_paste:
        env["TEST_RUNNER_QLK_CHAT_PASTE_DEVICE"] = args.device
    log, bundle = target.with_suffix(".log"), target.with_suffix(".xcresult")
    command = ["xcodebuild", "-xctestrun", args.run, "-destination",
               f"platform=iOS Simulator,id={args.device}", "-parallel-testing-enabled", "NO",
               "-collect-test-diagnostics", "never", "-resultBundlePath", bundle,
               *selectors(names, host), "test-without-building"]
    print(target, len(names), flush=True)
    with log.open("x") as output:
        code = subprocess.run(command, stdout=output, stderr=subprocess.STDOUT, env=env).returncode
    try:
        report = results(bundle, log, host)
    except (subprocess.CalledProcessError, ValueError, KeyError) as error:
        report = {"devices": [], "database": False, "tests": {}, "issues": [str(error)]}
    else:
        try:
            report["runtimeWarnings"] = warning_counts(bundle)
        except (subprocess.CalledProcessError, ValueError, KeyError) as error:
            report["issues"].append(f"无法核对运行时警告 {error}")
    report["exitCode"] = code
    if args.isolate_paste and paste_count:
        if log.read_text(errors="replace").count("已准备专用模拟器粘贴样例") != paste_count:
            report["issues"].append("粘贴测试本地样例数量不符")
    evaluate(report, names, args.device, host)
    target.with_suffix(".json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(key, "通过", report["passed"], "失败", report["failed"], "跳过", report["skipped"],
          "遗漏", len(report["missing"]), "动画通知等待", sum(report.get("animationWaits", {}).values()),
          "事件循环通知等待", len(report.get("eventLoopWaitDetails", [])),
          "运行时警告", report.get("runtimeWarnings", {}).get("total", "未核对"),
          "检查结果", report["ok"], flush=True)
    return report


def markdown(reports):
    lines = ["# 聊天模拟器验证", "", "| 分组 | 通过 | 失败 | 跳过 | 漏测 | 核对 |", "|---|---:|---:|---:|---:|---|"]
    details = []
    for key, report in reports.items():
        state = "通过" if report["ok"] else "需核查"
        lines.append(f"| {key} | {report['passed']} | {report['failed']} | {report['skipped']} | "
                     f"{len(report['missing'])} | {state} |")
        details.append(f"## {key}（退出码 {report['exitCode']}）")
        for d in report["devices"]:
            details.append(f"{d['modelName']} · iOS {d['osVersion']} · {d['deviceId']}")
        for field, label in (("issues", "异常"), ("missing", "遗漏"), ("unexpected", "清单外"), ("unmarked", "无数据库标记")):
            details.extend(f"- {label} {item}" for item in report[field])
        for name, count in sorted(report.get("animationWaits", {}).items()):
            details.append(f"- XCTest 未收到动画完成通知 {count} 次，{name}")
        for field, label in (("animationWaitDetails", "动画完成"), ("eventLoopWaitDetails", "事件循环空闲")):
            for wait in report.get(field, []):
                interval = f"{wait['seconds']:.2f} 秒" if wait["seconds"] is not None else "时长未知"
                details.append(f"- {wait['method']} 最近手势 {wait['lastGesture'] or '未知'}，等待空闲至{label}通知缺失 {interval}")
        if "runtimeWarnings" in report:
            warnings = report["runtimeWarnings"]
            sources = warnings["priorityInversions"]
            details.append(f"- 运行时警告 {warnings['total']} 条，其中线程优先级反转 {sum(sources.values())} 条")
            details.extend(f"  - {name} {count} 条" for name, count in sorted(sources.items()))
        details.extend(f"- {row['result']} {name}" for name, row in sorted(report["tests"].items()))
    return "\n".join(lines) + "\n\n" + "\n".join(details) + "\n"


def main():
    groups = {}
    available = inventory()
    for name in available:
        groups.setdefault(group(name), []).append(name)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--summary", type=Path, nargs="+", help="依次传入主清单 JSON，输出逐项 Markdown")
    parser.add_argument("--run", type=Path, help="Demo build-for-testing 生成的 xctestrun")
    parser.add_argument("--device", help="专用模拟器 UDID")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--profile", choices=PROFILES, help="ui/full 使用 iPhone，iPad 另跑 --group pad")
    parser.add_argument("--group", choices=groups, action="append")
    parser.add_argument("--test", action="append", help="单独复测，格式为 测试类/方法名")
    parser.add_argument("--allow-save", action="store_true", help="允许向专用模拟器相册保存实况和 GIF")
    parser.add_argument("--isolate-paste", action="store_true", help="仅在专用模拟器上用本地测试样例替换原剪贴板")
    parser.add_argument("--summary-stage", choices=SUMMARY_SECTIONS, help="除历史 P2-G 外，汇总时检查同名日志里的构建入口")
    args = parser.parse_args()
    if args.summary_stage and not args.summary:
        parser.error("--summary-stage 仅用于汇总")
    if args.summary:
        if any(value for key, value in vars(args).items() if key not in ("summary", "summary_stage")):
            parser.error("--summary 只读取已有报告，请单独调用")
        if len(set(path.resolve() for path in args.summary)) != len(args.summary):
            parser.error("同一份报告不能重复汇总")
        stage = args.summary_stage or "P2-G"
        return summary(inventory(stage), args.summary, stage)
    if args.profile and (args.group or args.test):
        parser.error("--profile 不能与 --group 或 --test 混用")
    if len(set(args.group or [])) != len(args.group or []):
        parser.error("不能重复选择测试组")
    selections = profile_groups(args.profile, groups) if args.profile else {key: groups[key] for key in args.group or []}
    if args.test:
        if set(args.test) - set(available):
            parser.error("请选择主清单内的方法")
        selections["extra"] = args.test
    requested = [name for names in selections.values() for name in names]
    if len(requested) != len(set(requested)) or any(not names for names in selections.values()):
        parser.error("测试组为空或重复选择")
    if args.list:
        for key, names in sorted((selections or groups).items()):
            print(key, len(names))
        return
    if not (args.run and args.run.is_file() and args.device and args.output and selections):
        parser.error("请指定 --run、--device、--output 及 --profile、--group 或 --test")
    if any(name.endswith("/" + SAVE) for name in requested) and not args.allow_save:
        parser.error("保存样例需指定 --allow-save")
    if args.output.exists():
        parser.error("请选择新的输出目录")
    check_device(args.device, selections)
    args.output.mkdir(parents=True, exist_ok=False)
    reports = {}
    for key, names in selections.items():
        reports[key] = run_group(args, key, names)
        (args.output / "report.md").write_text(markdown(reports))
        if not reports[key]["tests"]:
            return 1
    return int(not all(report["ok"] for report in reports.values()))


if __name__ == "__main__":
    sys.exit(main())
