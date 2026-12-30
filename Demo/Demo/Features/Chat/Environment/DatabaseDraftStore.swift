import ChatCore
import ChatRuntime
import Foundation

/// 提交调用同步入队，磁盘工作异步执行；读、写、删除共享严格的提交顺序。
@MainActor
protocol ChatDraftStoring: AnyObject {
    /// 读取指定会话的草稿，并将可恢复资源复制到调用方拥有的目录。
    ///
    /// - Parameters:
    ///   - conversationID: 与保存时一致的稳定会话标识。
    ///   - directory: 页面附件目录，恢复后的文件由页面负责清理。
    /// - Returns: 读取任务；没有草稿时返回空结果，快照损坏、版本不支持或文件操作失败时以错误结束。
    func load(conversationID: String, into directory: URL) -> Task<ChatDraftLoadResult, Error>
    /// 保存完整快照及其独立资源副本，空快照等同于删除。
    ///
    /// - Parameter snapshot: 包含语义正文和已就绪附件的快照；调用方须在任务结束前保持源文件有效。
    /// - Returns: 保存任务；资源准备成功后才替换快照，失败时保留上一份完整版本并返回错误。
    func save(_ snapshot: ChatDraftSnapshot) -> Task<Void, Error>
    /// 删除指定会话的快照及其资源，不影响其他会话。
    ///
    /// - Parameter conversationID: 要清除的会话标识。
    /// - Returns: 删除任务；草稿不存在时成功完成，文件系统拒绝删除时返回错误。
    func remove(conversationID: String) -> Task<Void, Error>
}

extension ChatDraftEditor: ChatDraftStoring {}
