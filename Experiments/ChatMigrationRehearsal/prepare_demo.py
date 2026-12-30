"""用固定版本生成普通外部宿主。只改新临时目录，默认使用原样的候选包。"""

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from prepare import ADAPTERS, BASE, HERE, ROOT, original_sources
from test_ownership import install_host


def enable_fixtures(dest):
    """只针对临时清单和应用目标开启编译条件，不改写包源码。"""
    manifest = dest / "Packages/ChatKit/Package.swift"
    source = manifest.read_text()
    for name in ["ChatMock", "ChatRuntime"]:
        pattern = r'(\.target\(name: "' + name + r'", dependencies: \[[^\n]+?\])\)'
        source, count = re.subn(pattern, r'\1, swiftSettings: [.define("CHAT_REHEARSAL", .when(configuration: .debug))])', source)
        if count != 1:
            raise ValueError(f"{name} 目标已变化，不能启用故障验证")
    manifest.write_text(source)
    project = dest / "Demo/Demo.xcodeproj/project.pbxproj"
    text = project.read_text()
    debug = 'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)"'
    if text.count(debug) != 1:
        raise ValueError("宿主 Debug 配置已变化")
    project.write_text(text.replace(debug, debug.replace("DEBUG ", "DEBUG CHAT_REHEARSAL ")))
    shutil.copyfile(HERE / "SimulatorFixtures.swift", dest / "Demo/Demo/SimulatorFixtures.swift")


def prepare_host_source(path, text):
    """只在演练副本中为使用聊天语义的宿主源文件加入模块导入。"""
    if "Features/Chat/" in str(path) or re.search(
        r"\b(?:Chat|IM[A-Z]|MockIM|Message|Attachment|Media|Draft|LinkAttachment|FileAttachment|AudioAttachment)", text
    ):
        return "import ChatCore\nimport ChatRuntime\nimport ChatMock\n" + text
    return text


def prepare_demo(faults=False):
    originals = original_sources()
    parent = Path(tempfile.mkdtemp(prefix="qlk-host-"))
    dest = parent / "QuickLayoutKit"
    dest.mkdir()
    # 不带入开发者个人配置、临时工程与未提交的 Demo 改动。
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", BASE, "Demo", "Sources", "Tests", "Package.swift",
                        "Package.resolved", "QuickLayoutKit.xcworkspace"], cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["tar", "-xf", "-", "-C", dest], stdin=archive, check=True)
    for folder in ["Packages/ChatKit", "Examples/ChatStandalone"]:
        shutil.copytree(ROOT / folder, dest / folder,
                        ignore=shutil.ignore_patterns(".build", ".swiftpm", "xcuserdata", ".DS_Store"))
    # 移出应用的同步目录，宿主只保留媒体草稿展示和角标。旧适配器仅在测试目标使用。
    for old in originals + ADAPTERS:
        target = parent / "Excluded" / old
        target.parent.mkdir(parents=True, exist_ok=True)
        (dest / old).rename(target)
    app = dest / "Demo/Demo"
    model = (parent / "Excluded/Demo/Demo/Features/Chat/Models/MediaAttachment.swift").read_text()
    presentation = model[model.index("/// 照片选择器中仍在导入"):]
    badge = model[model.index("    /// 草稿原有动态角标"):].splitlines()[:2]
    (app / "Features/Chat/Models/MediaDraftPresentation.swift").write_text(
        "import Foundation\n\nextension MediaItem {\n" + "\n".join(badge) + "\n}\n\n" + presentation)
    for path in app.rglob("*.swift"):
        source = path.read_text()
        adapted = prepare_host_source(path.relative_to(dest), source)
        if source != adapted:
            path.write_text(adapted)
    subprocess.run(["git", "apply", HERE / "ExternalHost.patch"], cwd=dest, check=True)
    # 工程使用制表符缩进，单独生成零上下文差异。仅在固定基线的临时副本应用，并核实完整结果。
    subprocess.run(["git", "apply", "--unidiff-zero", HERE / "ExternalProject.patch"], cwd=dest, check=True)
    project = dest / "Demo/Demo.xcodeproj"
    digest = subprocess.check_output(["git", "hash-object", project / "project.pbxproj"], cwd=dest, text=True)
    if digest.strip() != "d545d0fe6c52826404c34a51237f295b2ebedf49":
        raise ValueError("演练工程与已验收版本不一致，请复核工程差异")
    install_host(dest)
    if faults:
        enable_fixtures(dest)
    subprocess.run(["plutil", "-lint", "-s", project / "project.pbxproj"], check=True)
    # 保留原有 DemoTests 和 DemoUITests 两个测试目标及全部测试入口。
    for path in app.rglob("*.swift"):
        if re.search(r"@testable|@_spi|import (?:ChatStorage|GRDB)\b", path.read_text()):
            raise ValueError(f"外部宿主越过公共接口边界 {path.name}")
    if "-package-name" in (project / "project.pbxproj").read_text():
        raise ValueError("宿主不得借用包身份")
    return dest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--faults", action="store_true", help="在隔离副本启用原模拟器故障用例")
    print(prepare_demo(parser.parse_args().faults))
