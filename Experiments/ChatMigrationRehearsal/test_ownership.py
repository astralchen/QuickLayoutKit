"""把固定基线的测试划分给隔离包和宿主测试，不改变仓库原件。"""

from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from prepare import ADAPTERS, BASE, HERE, ROOT


# 使用整文件归属。需要 UIKit、应用装配或窗口的混合测试保留在宿主。
PACKAGE_TESTS = {
    "Chat" + name + "Tests.swift" for name in (
        "Account", "Adapter", "Database", "LegacyMedia", "MediaRecovery", "Receipt", "Reconnect",
        "Recovery", "RemoteMedia", "SearchIndex", "SemanticContract", "Service",
        "Transfer", "Window",
    )
}
IMPORTS = """@testable import ChatCore
@testable import ChatStorage
@testable import ChatRuntime
@testable import ChatMock
"""


def original(path):
    return subprocess.check_output(["git", "show", f"{BASE}:{path}"], cwd=ROOT, text=True)


def fixtures(folder):
    for path in ADAPTERS:
        (folder / Path(path).name).write_text(IMPORTS + original(path))
    # 旧协议的账号协调器只用于驱动注入测试，与应用实际的 ChatAccountSession 区分。
    source = original("Demo/Demo/Features/Chat/Environment/ChatAccountSession.swift")
    source = source.replace("ChatAccountSession", "FixtureAccountSession").replace("ChatAccountWindow", "FixtureWindow")
    (folder / "FixtureAccountSession.swift").write_text(IMPORTS + source.replace("ChatEnvironment", "ChatSession"))
    shutil.copyfile(HERE / "TestBackend.swift", folder / "TestBackend.swift")


def adapt(name, source):
    text = source.replace("Demo.Attachment", "ChatCore.Attachment").replace("ChatEnvironment", "ChatSession")
    if name in PACKAGE_TESTS or name in {"ChatSynchronizationTests.swift", "ChatScaleTests+Lifecycle.swift"}:
        text = text.replace("ChatAccountSession", "FixtureAccountSession")
        text = text.replace("ChatAccountWindow", "FixtureWindow")
    text = re.sub(r"ChatSession\(account: (?=[^\n]*transport:)", "ChatSession(fixture: ", text)
    if name in PACKAGE_TESTS:
        # 这两个迁入的模拟登录场景连续换库，校验任务与读池使用相同的用户操作优先级。
        switches = {"ChatAccountTests.swift": "switchAccountsKeepsDataAndJobsSeparate",
                    "ChatAdapterTests.swift": "switchesBackendsWithoutSharingState"}
        if name in switches:
            signature = f"@MainActor @Test func {switches[name]}() async throws {{"
            if text.count(signature) != 1:
                raise ValueError(f"登录测试签名变化 {name}")
            text = text.replace(signature, signature + """
        try await Task(priority: .userInitiated) { @MainActor in try await verifySwitch() }.value
    }

    @MainActor private func verifySwitch() async throws {""")
        if name == "ChatMediaRecoveryTests.swift":
            text = text.replace("ChatSession(account: ", "ChatSession(fixture: ")
            text = text.replace("ChatContact.lin.rawValue", '"chat.lin"')
        text = text.replace("Bundle.main.url(forResource:", "Bundle.module.url(forResource:")
        text = text.replace("@testable import Demo", "")
    return IMPORTS + text


def install_package(package):
    manifest = package / "Package.swift"
    text = manifest.read_text()
    line = '        .testTarget(name: "ChatRuntimeTests"'
    if text.count(line) != 1:
        raise ValueError("候选包测试目标已变化")
    manifest.write_text(text.replace(line, line.replace("ChatRuntimeTests", "MigrationTests") +
        ', dependencies: ["ChatCore", "ChatStorage", "ChatRuntime", "ChatMock", database], '
        'resources: [.copy("AttachmentPreviewResources.bundle")]),\n' + line))
    tests = package / "Tests/MigrationTests"
    tests.mkdir()
    fixtures(tests)
    # 只复制固定基线的测试资源，避免依赖 Bundle.main 或把素材引入交付产品。
    bundle = "Demo/Demo/Resources/AttachmentPreviewResources.bundle"
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", BASE, bundle], cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["tar", "-xf", "-", "--strip-components", "3", "-C", tests], stdin=archive, check=True)
    for name in sorted(PACKAGE_TESTS):
        (tests / name).write_text(adapt(name, original("Demo/DemoTests/" + name)))


def install_host(dest):
    """混合测试可以检查内部结果，应用目标仍只使用公共 API。"""
    folder = dest / "Demo/DemoTests"
    moved = dest.parent / "ArchivedTests"
    moved.mkdir()
    fixtures(folder)
    # 事务完整性断言在迁入测试与宿主混合用例中共用，始终从同一基线提取。
    recovery = original("Demo/DemoTests/ChatRecoveryTests.swift")
    integrity = recovery[recovery.index("extension ChatDatabase {"):recovery.index("extension ChatRecoveryTests {")]
    reconnect = original("Demo/DemoTests/ChatReconnectTests.swift")
    helper = reconnect[reconnect.index("@available(iOS 26.0, *)\nextension ChatService {"):]
    (folder / "RecoveryChecks.swift").write_text(IMPORTS + "import Foundation\nimport GRDB\nimport Testing\n" +
                                                 integrity + helper[:helper.index("extension ChatReconnectTests {")])
    # 资源导入回归仍需读取宿主包内样本，原导入帮助方法仅编入测试。
    seed = original("Demo/Demo/Features/Chat/Environment/ChatSampleHistory.swift")
    seed = re.sub(r" +#if DEBUG.*?#endif\n", "", seed, flags=re.S)
    (folder / "SampleFixture.swift").write_text(IMPORTS + "@testable import Demo\n" + seed)
    for name in PACKAGE_TESTS:
        (folder / name).rename(moved / name)
    for path in folder.glob("*.swift"):
        if path.name == "InheritedDirectionRefreshTests.swift":
            path.write_text("import ChatCore\n" + path.read_text())
            continue
        if not (path.name.startswith(("Chat", "ApplicationTests+Chat")) or
                path.name in {"ConversationDirectoryTests.swift", "MessageSending.swift"}):
            continue
        source = adapt(path.name, path.read_text()).replace("DatabaseDraftStore", "ChatDraftEditor")
        if path.name == "ChatStoredInteractionTests.swift":
            source = source.replace("MockVoiceReply.generate(in: media, synthesizer: synth)",
                                    "ChatSession.persist(MockVoiceReply.generate(synthesizer: synth), in: media)")
        if path.name == "ChatSceneTests.swift":
            source = source.replace("IMFailure.identityConflict", "ChatClientError.identityConflict")
        if path.name == "ConversationDirectoryTests.swift":
            source = source.replace("let blocker = drafts.submit(in: id)",
                                    "let blocker: Task<Void, Error> = drafts.enqueue(for: id)")
            source = re.sub(r"ConversationDirectory\(photoDirectory: (\w+)\.wallpapers\)",
                            r"ConversationDirectory(session: \1)", source)
            source = source.replace("let directory = ConversationDirectory(photoDirectory: folder)", """let session = ChatSession(account: "preview", root: folder)
        defer { await session.close() }
        try await session.ready()
        let directory = ConversationDirectory(session: session)""")
            source = source.replace("let repo = try await environment.service.value.repository",
                                    "try await environment.ready()\n        let repo = try await environment.service.value.repository")
        if path.name == "ChatDraftTests.swift":
            source = source.replace("throws: IMFailure.identityConflict", "throws: ChatClientError.identityConflict")
            source = source.replace('''try await f.store.submit(in: "chat") { revision in
            try await service.submit([.attachment(restored[1])], to: "chat", draftRevision: revision, lastClientID: "remaining")
        }.value''', '''try await f.store.submit([.attachment(restored[1])], to: "chat").value''')
        path.write_text(source)
