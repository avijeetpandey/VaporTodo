import Vapor
import Queues
import Fluent
import Foundation

struct TodoExportPayload: Codable {
    let requestID: String
}

struct TodoExportJob: AsyncJob {
    typealias Payload = TodoExportPayload

    func dequeue(_ context: QueueContext, _ payload: TodoExportPayload) async throws {
        let db = context.application.db
        let todos = try await Todo.query(on: db)
            .sort(\.$createdAt, .descending)
            .all()

        let responses = try todos.map { try $0.toResponse() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(responses)

        let exportDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("todo-exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let file = exportDir.appendingPathComponent("\(payload.requestID).json")
        try data.write(to: file)

        context.logger.info("TodoExportJob: \(todos.count) todos exported to \(file.path)")
    }
}
