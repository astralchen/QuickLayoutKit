"""检查普通独立示例实际构建的产品。只读 DerivedData，诊断文件留在临时目录。"""

import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def audit(build, packages):
    modules = build / "Build/Products/Debug-iphonesimulator"
    sqlite = packages / "checkouts/GRDB.swift/Sources/GRDBSQLite"
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
    with tempfile.TemporaryDirectory() as folder:
        flags = ["-target", "arm64-apple-ios15.0-simulator", "-sdk", sdk, "-module-cache-path",
                 str(Path(folder) / "Cache"), "-I", str(modules), "-I", str(sqlite)]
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
            "MediaDraftPresentation", "LocalChatMock.FirstSendFault",
        ]] + ["func check(_ seed: ChatSeed) { _ = seed.simulateMissingFile }",
              "func check(_ draft: ChatDraftSnapshot) { _ = draft.version }"]
        probe.write_text(positive + "\n".join(invalid) + "\n")
        result = subprocess.run(command, stderr=subprocess.PIPE, text=True)
        lines = [int(n) for n in re.findall(r"Probe\.swift:(\d+):\d+: error:", result.stderr)]
        first = len(positive.splitlines()) + 1
        if result.returncode == 0 or sorted(lines) != list(range(first, first + len(invalid))):
            raise ValueError(f"访问检查出现非预期结果\n{result.stderr}")
        print("普通入口通过，拒绝访问", len(lines), "项")


if __name__ == "__main__":
    # 指定 -clonedSourcePackagesDirPath 的构建可传入第二个路径，避免误查其他版本的 SQLite 模块。
    build = Path(sys.argv[1]).resolve()
    audit(build, Path(sys.argv[2]).resolve() if len(sys.argv) == 3 else build / "SourcePackages")
