"""从固定提交核对旧测试归属、声明名和断言数。此检查不替代实际执行。"""

import collections
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from prepare import BASE, ROOT


# 使用整文件归属。需要 UIKit、应用装配或窗口的混合测试保留在宿主。
PACKAGE_TESTS = {
    "Chat" + name + "Tests.swift" for name in (
        "Account", "Adapter", "Database", "LegacyMedia", "MediaRecovery", "Receipt", "Reconnect",
        "Recovery", "RemoteMedia", "SearchIndex", "SemanticContract", "Service",
        "Transfer", "Window",
    )
}


def signatures(text):
    # Swift Testing 的参数化方法仅计一次，实际实例数另查 xcresult。
    source = re.sub(r"(?m)^\s*//.*$", "", text)
    swift = re.findall(r"@Test\b(?:(?!@Test\b).)*?\bfunc\s+(\w+)\s*\(", source, re.S)
    xctest = re.findall(r"\bfunc\s+(test[A-Z]\w*)\s*\(", source)
    checks = re.findall(r"#expect\b|#require\b|Issue\.record\b|\bXCT(?:Assert\w*|Fail|Unwrap)\b", source)
    return collections.Counter(swift + xctest), collections.Counter(checks)


def audit(host, package):
    # 共享的完整性检查从旧测试文件提取后只保留一个定义。核对原始函数体，再合计其断言。
    support = package / "Tests/MigrationTests/Support/RecoveryChecks.swift"
    helpers = support.read_text()
    for name in ("verifyRecoveryIntegrity", "beginRecovery"):
        if helpers.count("func " + name + "(") != 1:
            raise ValueError(f"共享检查重复或缺失 {name}")
    with tempfile.TemporaryDirectory() as temp, tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", BASE, "Demo/DemoTests", "Demo/DemoUITests"],
                       cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["tar", "-xf", "-", "-C", temp], stdin=archive, check=True)
        counts = collections.defaultdict(collections.Counter)
        originals = Path(temp) / "Demo"
        names = {p.name for p in (originals / "DemoTests").glob("*.swift")}
        if len(names) != 181 or not PACKAGE_TESTS <= names:
            raise ValueError("原始单测文件清单变动")
        for old in sorted(originals.rglob("*.swift")):
            path = old.relative_to(originals)
            app_file = host / "Demo" / path
            package_file = package / "Tests/MigrationTests" / old.name
            owner = "MigrationTests" if old.name in PACKAGE_TESTS else path.parts[0]
            if app_file.is_file() == package_file.is_file():
                raise ValueError(f"重复或遗漏 {path}")
            new = package_file if owner == "MigrationTests" else app_file
            original = old.read_text()
            updated = new.read_text()
            if old.name in {"ChatRecoveryTests.swift", "ChatReconnectTests.swift"}:
                start, end = (("extension ChatDatabase {", "extension ChatRecoveryTests {")
                              if old.name == "ChatRecoveryTests.swift" else
                              ("@available(iOS 26.0, *)\nextension ChatService {", "extension ChatReconnectTests {"))
                first = original.index(start)
                block = original[first:original.index(end, first)].strip()
                if block not in helpers or block in updated:
                    raise ValueError(f"共享检查内容或归属变化 {path}")
                updated += "\n" + block
            methods, checks = signatures(original)
            if (methods, checks) != signatures(updated):
                raise ValueError(f"方法或断言数量变化 {path}")
            if owner == "DemoUITests" and old.read_bytes() != new.read_bytes():
                raise ValueError(f"原黑盒用例有变动 {path}")
            counts[owner].update(files=1, methods=sum(methods.values()), checks=sum(checks.values()))
            if owner == "MigrationTests" or original != updated:
                print(owner, old.name, sum(methods.values()), sum(checks.values()))
        for owner, count in counts.items():
            print(owner, dict(count))


if __name__ == "__main__":
    if len(sys.argv) == 1:
        audit(ROOT, ROOT / "Packages/ChatKit")
    elif len(sys.argv) == 3:
        audit(Path(sys.argv[1]), Path(sys.argv[2]))
    else:
        raise SystemExit("请同时指定宿主与包路径，或省略二者检查当前工程")
