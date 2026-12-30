"""检查独立示例或 Demo 的模拟器产品。只读 DerivedData，诊断文件留在临时目录。"""

import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile


def check_access(command, probe, prefix, probes, allowed):
    probe.write_text(prefix + "\n".join(probes) + "\n")
    result = subprocess.run(command, stderr=subprocess.PIPE, text=True)
    if allowed:
        if result.returncode:
            raise ValueError(f"模拟器专用入口不可用\n{result.stderr}")
        return
    # 每个表达式独占一行。缺少模块、编译器退出或只拒绝部分接口都不能通过。
    lines = [int(n) for n in re.findall(r"Probe\.swift:(\d+):\d+: error:", result.stderr)]
    first = len(prefix.splitlines()) + 1
    if (result.returncode == 0 or sorted(lines) != list(range(first, first + len(probes)))
            or "no such module" in result.stderr):
        raise ValueError(f"访问检查出现非预期结果\n{result.stderr}")


def audit_demo(app, debug):
    # Xcode 可能把模拟器产品静态链接到主程序，也可能放入包框架或调试动态库。
    markers = {"QLK_CHAT_HOLD_SEND", "QLK_CHAT_MISSED_REPLY", "QLK_CHAT_REGRESSION_ACCOUNT",
               "-imessage-fail-first-send", "-imessage-history-fail-once", "preview-unavailable",
               "FirstSendFault", "SimulatorFixtures", "simulateMissingFile", "suspendBeforeCommit", "skipReplyPush"}
    found = set()
    binaries = []
    for path in app.rglob("*"):
        if not debug and (path.suffix == ".xctest" or path.name == "ChatKit_MigrationTests.bundle"):
            raise ValueError(f"发现测试产物 {path}")
        if not path.is_file() or any(p.suffix == ".xctest" for p in path.parents):
            continue
        with path.open("rb") as stream:
            if stream.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                continue
            binaries.append(path)
            data = stream.read()
            found.update(key for key in markers if key.encode() in data)
    if app / "Demo" not in binaries:
        raise ValueError("找不到 Demo 主程序，请检查配置和构建目录")
    if debug and not markers.issubset(found):
        raise ValueError(f"Debug 对照缺少 {sorted(markers - found)}")
    if not debug and found:
        raise ValueError(f"Release 残留故障标记 {sorted(found)}")
    print(f"Demo 检查 {len(binaries)} 个二进制，命中 {len(found)}/{len(markers)} 个故障标记")


def audit(build, packages, configuration, demo):
    modules = build / f"Build/Products/{configuration}-iphonesimulator"
    debug = configuration == "Debug"
    sqlite = packages / "checkouts/GRDB.swift/Sources/GRDBSQLite"
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    with tempfile.TemporaryDirectory() as folder:
        flags = ["-target", "arm64-apple-ios15.0-simulator", "-sdk", sdk, "-module-cache-path",
                 str(Path(folder) / "Cache"), "-I", str(modules), "-I", str(sqlite)]
        if (modules / "PackageFrameworks").is_dir():
            flags += ["-F", str(modules / "PackageFrameworks")]
        expected = {"ChatCore": 24, "ChatRuntime": 10, "ChatMock": 1}
        for module, count in expected.items():
            subprocess.run(["xcrun", "swift-symbolgraph-extract", "-minimum-access-level", "public",
                            "-module-name", module, "-output-dir", folder, *flags], check=True)
            symbols = json.loads((Path(folder) / (module + ".symbols.json")).read_text())["symbols"]
            names = sorted(s["names"]["title"] for s in symbols if len(s["pathComponents"]) == 1)
            print(module, len(names), ", ".join(names))
            if len(names) != count:
                raise ValueError("顶层类型数量变化，请审查接口兼容性")
            for symbol in symbols:
                signature = "".join(f["spelling"] for f in symbol.get("declarationFragments", []))
                if re.search(r"IMProvider|ChatDatabase|ChatService|GRDB|FirstSendFault|simulateMissingFile|"
                             r"ChatMessageRepository|MediaDraft|ChatStorage", signature):
                    raise ValueError(f"发现不应交付的声明 {signature}")

        probe = Path(folder) / "Probe.swift"
        # 先证明模块与常规入口可用，再检查每个禁止访问的名字，避免把环境故障当成成功。
        positive = """import ChatCore
import ChatRuntime
import ChatMock
import ChatStorage
let _ = LocalChatMock.backend()
let _ = ChatClient.self
let _ = ChatSession.self
"""
        probe.write_text(positive)
        command = ["xcrun", "swiftc", "-typecheck", *flags, str(probe)]
        subprocess.run(command, check=True)
        invalid = [f"let _ = {name}.self" for name in [
            "ChatDatabase", "ChatService", "ChatMessageRepository", "IMProvider", "MockIMProvider",
            "MediaDraftPresentation",
        ]] + ["func check(_ draft: ChatDraftSnapshot) { _ = draft.version }"]
        faults = ["let _ = LocalChatMock.FirstSendFault.self", "let _ = LocalChatMock.testing",
                  "func check(_ seed: ChatSeed) { _ = seed.simulateMissingFile }"]
        check_access(command, probe, positive, invalid + faults, False)
        print("普通入口通过，拒绝访问", len(invalid + faults), "项")
        spi = positive.replace("import ChatRuntime", "@_spi(ChatSimulator) import ChatRuntime").replace(
            "import ChatMock", "@_spi(ChatSimulator) import ChatMock")
        check_access(command, probe, spi, faults, debug)
        print(configuration, "显式 SPI 允许" if debug else "显式 SPI 拒绝", len(faults), "项")
        if demo:
            # 宿主白盒测试需要传递可见的存储模块。分别编译，避免首个导入错误掩盖后面的模块。
            for name in ["ChatCore", "ChatStorage", "ChatRuntime", "ChatMock", "GRDB"]:
                check_access(command, probe, "", [f"@testable import {name}"], debug)
            print(configuration, "允许" if debug else "拒绝", "5 个模块的测试导入")
            audit_demo(modules / "Demo.app", debug)


if __name__ == "__main__":
    # 指定 -clonedSourcePackagesDirPath 的构建可传入第二个路径，避免误查其他版本的 SQLite 模块。
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("packages", type=Path, nargs="?")
    parser.add_argument("--configuration", choices=["Debug", "Release"], default="Debug")
    parser.add_argument("--demo", action="store_true", help="同时检查 Demo.app 的二进制和测试资源")
    args = parser.parse_args()
    audit(args.build.resolve(), (args.packages or args.build / "SourcePackages").resolve(),
          args.configuration, args.demo)
