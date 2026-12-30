"""回归脚本的离线校验，不需要启动模拟器。"""
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch


runner = runpy.run_path(str(Path(__file__).with_name("test-chat-regression.py")))
device = {"deviceId": "A", "platform": "iOS Simulator", "modelName": "iPhone 14", "osVersion": "26.5"}


class ReportTests(unittest.TestCase):
    def check(self, rows, names, host=True, **changes):
        report = dict(devices=[device], tests=rows, issues=[], exitCode=0)
        report.update(changes)
        runner["evaluate"](report, names, "A", host)
        return report["ok"]

    def test_presentation_after_test_completion_is_an_issue(self):
        import json
        from unittest.mock import Mock

        # 结果包可以全绿，未挂窗的系统选择器仍会延迟输出警告。
        tree = {"devices": [device], "testNodes": [
            {"nodeType": "Test Case", "nodeIdentifier": "A/one()", "result": "Passed"}]}
        log = Mock()
        with patch("subprocess.check_output", return_value=json.dumps(tree)):
            log.read_text.return_value = "✔ Test one() passed.\n"
            self.assertFalse(runner["results"](None, log, host=True)["issues"])
            for modal in ("UIAlertController", "UIDocumentPickerViewController"):
                log.read_text.return_value += (
                    f"[Presentation] Attempt to present <{modal}> on <ChatViewController> "
                    "whose view is not in the window hierarchy.\n")
            report = runner["results"](None, log, host=True)
        self.assertEqual(report["issues"], ["UIKit 在页面尚未挂到窗口时尝试展示弹层，共 2 条"])
        self.assertFalse(self.check(report["tests"], ["A/one"], issues=report["issues"]))

    def test_bad_results(self):
        names = ["A/one"]
        rows = {"A/one": {"result": "Passed"}}
        self.assertTrue(self.check(rows, names))
        self.assertFalse(self.check({}, names))
        self.assertFalse(self.check(rows, names + ["A/two"]))
        self.assertFalse(self.check(rows, ["A/two"]))
        self.assertFalse(self.check(rows, names, exitCode=65))
        self.assertFalse(self.check(rows, names, devices=[dict(device, deviceId="B")]))
        self.assertFalse(self.check(rows, names, issues=["安装失败"]))
        for status in ["Skipped", "Failed", "Unknown"]:
            self.assertFalse(self.check({"A/one": {"result": status}}, names))

    def test_native_control_only(self):
        for name, expected in [(runner["NATIVE"], True), (runner["NATIVE_PHONE"], True),
                               ("ChatMoneyComparisonUITests/testChatBubble", False),
                               ("ChatKeyboardUITests/testDetectedPhoneMenu", False)]:
            self.assertEqual(self.check({name: {"result": "Passed"}}, [name], host=False), expected)

    def test_money_timing_requires_each_duration_and_database_markers(self):
        groups = runner["profile_groups"]("money-timing", {})
        for key, names in groups.items():
            self.assertEqual(len(set(names)), 2)
            rows = {name: {"result": "Passed"} for name in names}
            self.assertEqual(self.check(rows, names, host=False), key == "nativeMoney")
            self.assertTrue(self.check({n: dict(row, marker=True) for n, row in rows.items()}, names, host=False))
        native = groups["nativeMoney"]
        self.assertFalse(self.check({runner["NATIVE"]: {"result": "Failed"},
                                     runner["NATIVE_BRIEF"]: {"result": "Passed"}}, native, host=False))

    def test_menu_timing_keeps_original_and_repeated_actions_separate(self):
        selected = runner["profile_groups"]("menu-timing", {})
        self.assertEqual(len(selected["first"]), 2)
        self.assertTrue(set(selected["first"]).issubset(runner["inventory"]()))
        self.assertEqual(len(set(selected["repeated"])), 3)
        self.assertTrue(set(selected["repeated"]).isdisjoint(runner["inventory"]()))
        for name in selected["repeated"]:
            self.assertFalse(self.check({name: {"result": "Passed"}}, [name], host=False))

    def test_detection_control_is_separate(self):
        groups = {}
        for name in runner["inventory"]():
            groups.setdefault(runner["group"](name), []).append(name)
        selected = runner["profile_groups"]("detection", groups)
        self.assertEqual(len(selected["detection"]), 8)
        self.assertIn("ChatKeyboardUITests/testDetectedPhoneMenu", selected["detection"])
        self.assertIn("ChatMessageMenuUITests/testDetectedLinkLongPressUsesMessageMenu", selected["detection"])
        self.assertEqual(selected["nativePhone"], [runner["NATIVE_PHONE"]])
        self.assertTrue(runner["NATIVE_CONTROLS"].isdisjoint(selected["detection"]))
        waits = runner["profile_groups"]("menu-waits", groups)
        self.assertEqual(len(set(waits["menuWaits"])), 2)
        self.assertTrue(set(waits["menuWaits"]).issubset(selected["detection"]))
        self.assertEqual(waits["nativePhone"], selected["nativePhone"])

    def test_wait_interval_requires_adjacent_idle_in_same_method(self):
        start = "Test Case '-[DemoUITests.A testOne]' started."
        end = "Test Case '-[DemoUITests.A testOne]' passed (71 seconds)."
        idle = "    t =    10.11s     Wait for com.sondra.Demo to idle"
        wait = "    t =    70.16s " + runner["ANIMATION_WAIT"]
        log = "\n".join([start, '    t = 8.10s Press "private text"', idle, wait, wait,
                         idle, "    t = 11.11s Find the Button", wait, idle, end, wait,
                         start, idle, "    t = 1.00s " + runner["ANIMATION_WAIT"]])
        _, counts, details, loops = runner["ui_events"](log)
        self.assertEqual(loops, [])
        self.assertEqual(counts, {"A/testOne": 4, "未定位到方法": 1})
        self.assertEqual([d["seconds"] for d in details], [60.05, None, None, None, None])
        self.assertEqual(details[0]["lastGesture"], "Press")
        self.assertIsNone(details[3]["lastGesture"])
        self.assertIsNone(details[4]["lastGesture"])
        self.assertNotIn("private text", str(details))

    def test_event_loop_timeout_does_not_inflate_animation_waits(self):
        log = "\n".join(["Test Case '-[DemoUITests.A testPaste]' started.",
                         "    t = 17.31s Press TextView",
                         "    t = 18.95s     Wait for com.sondra.Demo to idle",
                         "    t = 79.13s         " + runner["EVENT_LOOP_WAIT"],
                         "    t = 139.21s " + runner["ANIMATION_WAIT"]])
        _, counts, details, loops = runner["ui_events"](log)
        self.assertEqual(counts, {"A/testPaste": 1})
        self.assertEqual([entry["seconds"] for entry in loops], [60.18])
        self.assertIsNone(details[0]["seconds"])

    def test_runtime_warning_sources_are_not_inferred(self):
        import json
        warning = {"message": "Investigate ways to avoid priority inversions"}
        located = dict(warning, sourceURL="file:///tmp/tests/MediaTests.swift")
        payload = json.dumps({"runtimeWarnings": [located, located, warning, {"message": "Other"}]})
        with patch("subprocess.check_output", return_value=payload):
            result = runner["warning_counts"]("bundle")
        self.assertEqual(result, {"total": 4, "priorityInversions": {"MediaTests.swift": 2, "无文件定位": 1}})
        with patch("subprocess.check_output", return_value="{}"), self.assertRaises(KeyError):
            runner["warning_counts"]("bundle")
        with patch("subprocess.check_output", return_value='{"runtimeWarnings": null}'), self.assertRaises(ValueError):
            runner["warning_counts"]("bundle")

    def test_animation_waits_are_attributed_without_hiding_failures(self):
        import json
        name = runner["NATIVE_PHONE"]
        case = {"nodeType": "Test Case", "nodeIdentifier": name, "result": "Passed"}
        payload = json.dumps({"testNodes": [case], "devices": [device]})
        prefix = "Test Case '-[DemoUITests." + name.replace("/", " ") + "]' "
        wait = "    t =    66.95s App animations complete notification not received, will attempt to continue."
        log = "\n".join([prefix + "started.", wait, wait, prefix + "passed (69 seconds).", wait])
        with patch("subprocess.check_output", return_value=payload), patch.object(Path, "read_text", return_value=log):
            report = runner["results"]("bundle", Path("phone.log"))
        self.assertEqual(report["animationWaits"], {name: 2, "未定位到方法": 1})
        self.assertFalse(report["database"])
        report["exitCode"] = 0
        runner["evaluate"](report, [name], "A", False)
        self.assertTrue(report["ok"])
        self.assertIn("动画完成通知 2 次，" + name, runner["markdown"]({"nativePhone": report}))
        report["tests"][name]["result"] = "Failed"
        runner["evaluate"](report, [name], "A", False)
        self.assertFalse(report["ok"])

    def test_duplicate_parameterized_method(self):
        import json
        case = {"nodeType": "Test Case", "nodeIdentifier": "ChatTransferTests/resumeDownload(cancel:)",
                "result": "Passed"}
        payload = json.dumps({"testNodes": [case, case], "devices": [device]})
        with patch("subprocess.check_output", return_value=payload):
            report = runner["results"]("bundle", Path(__file__), True)
        self.assertIn("ChatTransferTests/resumeDownload", report["tests"])
        self.assertTrue(report["issues"])

    def test_open_database_removed_despite_passing_assertions(self):
        import json
        case = {"nodeType": "Test Case", "nodeIdentifier": "ChatDraftTests/save()", "result": "Passed"}
        payload = json.dumps({"testNodes": [case], "devices": [device]})
        warning = "database integrity compromised by API violation: vnode unlinked while in use: /tmp/main.db"
        for log, expected in [("✔ Test passed", True), (warning, False)]:
            with patch("subprocess.check_output", return_value=payload), patch.object(Path, "read_text", return_value=log):
                report = runner["results"]("bundle", Path("host.log"), True)
            self.assertEqual(self.check(report["tests"], ["ChatDraftTests/save"], issues=report["issues"]), expected)

    def test_unbalanced_appearance_fails_passing_run(self):
        import json
        case = {"nodeType": "Test Case", "nodeIdentifier": "ChatMediaTests/show()", "result": "Passed"}
        payload = json.dumps({"testNodes": [case], "devices": [device]})
        warning = "Unbalanced calls to begin/end appearance transitions for <UIViewController>"
        with patch("subprocess.check_output", return_value=payload), patch.object(Path, "read_text", return_value=warning):
            report = runner["results"]("bundle", Path("host.log"), True)
        self.assertFalse(self.check(report["tests"], ["ChatMediaTests/show"], issues=report["issues"]))

    def test_device_preflight_rejects_wrong_target_before_boot(self):
        import json
        for version, kind in [("18-6", "iPhone-14"), ("26-5", "iPad-Pro")]:
            item = dict(udid="A", deviceTypeIdentifier="com.apple.CoreSimulator.SimDeviceType." + kind)
            data = {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-" + version: [item]}}
            with patch("subprocess.check_output", return_value=json.dumps(data)), patch("subprocess.run") as run:
                with self.assertRaises(SystemExit):
                    runner["check_device"]("A", {"extra": ["ChatKeyboardUITests/testDetectedMoneyConversion"]})
                run.assert_not_called()

    def test_host_argument_and_clipboard_scope(self):
        groups = runner["profile_groups"]("host", {})
        self.assertEqual(set(groups), {"host"})
        self.assertEqual(sum(name.startswith("ChatDeepPagingTests/") for name in groups["host"]), 2)
        self.assertEqual(sum(name.startswith("ChatPasteTests/realWindowP") for name in groups["host"]), 2)
        self.assertNotIn("ChatPasteTests", {name.split("/")[0] for name in runner["profile_groups"]("core", {})["host"]})

    def test_video_picker_is_separate_from_deterministic_draft(self):
        current = runner["inventory"]()
        previous = runner["inventory"]("P2-H16")
        self.assertIn("ChatAttachmentPreviewUITests/testLandscapeVideoDraftInitialSize", previous)
        self.assertEqual(current, previous + [runner["PICKER_VIDEO"]])
        self.assertEqual(current, runner["inventory"]("P2-H17"))
        self.assertEqual(current, runner["inventory"]("P3-H"))
        self.assertEqual(current, runner["inventory"]("P3-I"))
        self.assertEqual(current, runner["inventory"]("P3-J"))
        self.assertEqual(current, runner["inventory"]("P3-L"))
        self.assertEqual(current, runner["inventory"]("P3-M"))
        self.assertEqual(current, runner["inventory"]("P3-O"))
        self.assertEqual(runner["group"](runner["PICKER_VIDEO"]), "preview")

    def test_selection(self):
        methods = runner["host_inventory"]()
        self.assertIn("ChatHistoryTests/initialFailureRetriesAndEmptyPageFinishes", methods)
        self.assertIn("ChatDeepPagingTests/moveBackWhileReceivingAndSend", methods)
        self.assertIn("ChatReconnectTests/mockReconnect", runner["profile_groups"]("core", {})["host"])
        self.assertIn("ChatReconnectTests/reconnectDuringRecovery", methods)
        self.assertIn("ChatSynchronizationTests/supersededSyncDuringReconnect", methods)
        self.assertIn("ConversationDirectoryTests/wallpaperRollback", methods)
        self.assertIn("ConversationDirectoryTests/failedWallpaperWithQueuedEdit", methods)
        self.assertNotIn("ChatSceneTests", {name.split("/")[0] for name in methods})
        selectors = runner["selectors"](methods, True)
        self.assertIn("-only-testing:DemoTests/ApplicationTests/chatSendReplyAndReadFlowIsDeterministic()", selectors)
        self.assertNotIn("-only-testing:DemoTests/ApplicationTests", selectors)
        self.assertIn("-only-testing:MigrationTests/ChatReconnectTests", selectors)
        self.assertNotIn("-only-testing:DemoTests/ChatReconnectTests", selectors)
        self.assertIn("-only-testing:DemoTests/ChatSynchronizationTests", selectors)

    def test_frozen_reports(self):
        for stage in runner["SUMMARY_SECTIONS"]:
            if stage == "P2-G":
                continue  # 仅历史 G 清单允许跨构建汇总。
            with self.subTest(stage=stage):
                self.check_frozen_report(stage)

    def check_frozen_report(self, stage):
        import contextlib
        import io
        import json
        import tempfile
        name = "ChatAudioCardUITests/testAudioCardInRTLAtAccessibilityTextSize"
        with tempfile.TemporaryDirectory() as root:
            first, retry = [Path(root) / file for file in ("chat.json", "retry.json")]
            for path, result in [(first, "Failed"), (retry, "Passed")]:
                path.write_text(json.dumps(dict(devices=[device], database=True, issues=[],
                                                tests={name: dict(result=result, marker=True)})))
                path.with_suffix(".log").write_text('Command line invocation:\n    xcodebuild -xctestrun "/tmp/a b/demo.xctestrun" test-without-building\n')
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                self.assertEqual(runner["summary"]([name], [first, retry], stage), 0)
            self.assertIn(stage, output.getvalue())
            # 逐项报告链接到对应的完整回归阶段，历史 P2 保持原有短标题。
            sections = {"P3-H": "p3-h4", "P3-I": "p3-i4", "P3-J": "p3-j6", "P3-L": "p3-l4", "P3-M": "p3-m6", "P3-O": "p3-o5"}
            section = sections.get(stage, stage[3:].lower())
            self.assertIn("#" + section + "--", output.getvalue())
            self.assertIn("1 失败 → 2 通过", output.getvalue())
            retry.with_suffix(".log").write_text("xcodebuild -xctestrun /tmp/other.xctestrun test-without-building")
            with self.assertRaises(SystemExit):
                runner["summary"]([name], [first, retry], stage)
            retry.with_suffix(".log").unlink()
            with self.assertRaises(SystemExit):
                runner["summary"]([name], [first, retry], stage)

    def test_frozen_reports_separate_money_controls(self):
        for stage in runner["SUMMARY_SECTIONS"]:
            if stage == "P2-G":
                continue
            with self.subTest(stage=stage):
                self.check_money_controls(stage)

    def check_money_controls(self, stage):
        import contextlib
        import io
        import json
        import tempfile
        name = "ChatKeyboardUITests/testDetectedMoneyConversion"
        methods = runner["profile_groups"]("money", {})["amount"]
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "amount.json"
            path.with_suffix(".log").write_text("xcodebuild -xctestrun /tmp/demo.xctestrun test-without-building")
            report = dict(devices=[device], database=True, issues=[],
                          tests={key: dict(result="Passed", marker=True) for key in methods})
            path.write_text(json.dumps(report))
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                self.assertEqual(runner["summary"]([name], [path], stage), 0)
            self.assertIn("金额对照", output.getvalue())
            self.assertNotIn("testChatBubble", output.getvalue())
            report["tests"]["Unexpected/testOther"] = dict(result="Passed", marker=True)
            path.write_text(json.dumps(report))
            with self.assertRaises(SystemExit):
                runner["summary"]([name], [path], stage)

    def test_full_ui_partition(self):
        names = runner["inventory"]()
        groups = {}
        for name in names:
            groups.setdefault(runner["group"](name), []).append(name)
        phone = runner["profile_groups"]("ui", groups)
        self.assertNotIn("pad", phone)
        self.assertEqual(sorted(sum(phone.values(), []) + groups["pad"]), sorted(names))


if __name__ == "__main__":
    unittest.main()
