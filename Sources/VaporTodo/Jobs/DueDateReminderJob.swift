import Vapor
import Queues
import Fluent
import Foundation

struct DueDateReminderJob: AsyncScheduledJob {
    func run(context: QueueContext) async throws {
        let db = context.application.db
        let horizon = Date().addingTimeInterval(24 * 60 * 60)

        let upcoming = try await Todo.query(on: db)
            .filter(\.$isCompleted == false)
            .filter(\.$dueDate <= horizon)
            .filter(\.$dueDate >= Date())
            .sort(\.$dueDate, .ascending)
            .all()

        if upcoming.isEmpty {
            context.logger.info("DueDateReminderJob: no todos due in the next 24 hours")
            return
        }

        context.logger.info("DueDateReminderJob: \(upcoming.count) todo(s) due within 24 hours")
        for todo in upcoming {
            let due = todo.dueDate.map { ISO8601DateFormatter().string(from: $0) } ?? "unknown"
            context.logger.notice("REMINDER — todo '\(todo.title)' (id: \(todo.id?.uuidString ?? "?")) is due at \(due)")
        }
    }
}
