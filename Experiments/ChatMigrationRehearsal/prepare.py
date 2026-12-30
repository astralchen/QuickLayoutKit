"""在新的临时目录准备兼容性测试，旧源码只编入 LegacyTests。"""

from collections import Counter
from pathlib import Path
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BASE = "f41b2170751a2a2b1ffe35997af166cc86718d69"
CANDIDATE = ROOT / "Packages/ChatKit"


# 原有两种模拟适配器只由旧契约测试使用，随旧实现隔离编译，应用无需导入底层 IM 协议。
ADAPTERS = [
    "Demo/Demo/Features/Chat/Transport/" + name
    for name in ["MockAdapter.swift", "MockRemoteMedia.swift", "MockServerIM.swift", "MockVendorIM.swift"]
]


def original_sources():
    """从指定提交读取 Demo 原件，避免用候选实现生成旧数据。"""
    paths = subprocess.check_output(
        ["git", "ls-tree", "-r", "--name-only", BASE, "Demo/Demo/Features/Chat"],
        cwd=ROOT, text=True,
    ).splitlines()
    # 旧测试按文件名平铺。先检查实际源码路径，防止同名覆盖或漏掉子目录中的编译输入。
    root = CANDIDATE / "Sources"
    sources = list(root.rglob("*.swift"))
    names = {file.name for file in sources}
    modules = Counter(file.relative_to(root).parent.as_posix() for file in sources)
    if len(names) != len(sources) or modules != {
        "ChatCore": 11, "ChatStorage": 20, "ChatRuntime": 11, "ChatMock": 2,
    }:
        raise ValueError("候选源码重名或目标布局已变化，请复核源码归属")
    originals = [path for path in paths if Path(path).name in names]
    old = {Path(path).name for path in originals}
    if len(originals) != 36 or len(old) != 36 or not set(ADAPTERS) <= set(paths) or names - old != {
        "ChatBackend.swift", "ChatClient.swift", "ChatMessages.swift", "LocalChatMock.swift",
        "ChatHistoryPage.swift", "ChatBootstrap.swift", "ChatSessionAPI.swift", "ChatDraftEditor.swift",
    }:
        raise ValueError("源码归属与 I 阶段清单不一致，请先复核新旧版本")
    return originals


def prepare():
    originals = original_sources()
    manifest = (CANDIDATE / "Package.swift").read_text()
    anchor = '        .testTarget(name: "ChatRuntimeTests"'
    if manifest.count(anchor) != 1:
        raise ValueError("候选包测试目标已变化，请先复核依赖")
    target = '        .testTarget(name: "LegacyTests", dependencies: ["ChatRuntime", "ChatMock", database]),\n'
    destination = Path(tempfile.mkdtemp(prefix="qlk-rollback-")) / "ChatKit"
    destination.mkdir()
    for directory in ["Sources", "Tests"]:
        shutil.copytree(CANDIDATE / directory, destination / directory)
    shutil.copyfile(CANDIDATE / "Package.resolved", destination / "Package.resolved")
    (destination / "Package.swift").write_text(manifest.replace(anchor, target + anchor))
    tests = destination / "Tests/LegacyTests"
    tests.mkdir()
    for path in originals + ADAPTERS:
        data = subprocess.check_output(["git", "show", f"{BASE}:{path}"], cwd=ROOT)
        (tests / Path(path).name).write_bytes(data)
    shutil.copyfile(HERE / "RollbackTests.swift", tests / "RollbackTests.swift")
    return destination


if __name__ == "__main__":
    print(prepare())
