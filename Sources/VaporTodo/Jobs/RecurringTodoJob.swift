import Vapor
import Queues
import Fluent
import Foundation

struct RecurringTodoPayload: Codable {
    let todoID: String
}

struct RecurringTodoJob: AsyncJob {
    typealias Payload = RecurringTodoPayload

    func dequeue(_ context: QueueContext, _ payload: RecurringTodoPayload) async throws {
        guard let todoID = UUID(uuidString: payload.todoID) else {
            context.logger.warning("RecurringTodoJob: invalid todoID \(payload.todoID)")
            return
        }
        let db = context.application.db
        let repo = FluentTodoRepository(db: db)
        if let newTodo = try await RecurringTodoJob.createNextTodo(fromID: todoID, repository: repo) {
            context.logger.info("RecurringTodoJob: created recurring todo \(newTodo.id?.uuidString ?? "?") from \(todoID)")
        }
    }

    /// Creates the next occurrence of a recurring todo.
    /// Returns the new todo, or nil if the original is not found / has no recurrence rule / is not completed.
    @discardableResult
    static func createNextTodo(fromID todoID: UUID, repository: any TodoRepository) async throws -> Todo? {
        guard
            let todo = try await repository.find(id: todoID),
            todo.isCompleted,
            let rule = todo.recurrenceRule
        else { return nil }

        let nextDue = nextDueDate(from: todo.dueDate, rule: rule)
        let next = Todo(
            title: todo.title,
            isCompleted: false,
            description: todo.description,
            dueDate: nextDue,
            recurrenceRule: rule
        )
        try await repository.save(next)
        return next
    }

    private static func nextDueDate(from date: Date?, rule: String) -> Date? {
        guard let base = date else { return nil }
        let cal = Calendar.current
        switch rule.lowercased() {
        case "daily":   return cal.date(byAdding: .day,       value: 1,  to: base)
        case "weekly":  return cal.date(byAdding: .weekOfYear, value: 1, to: base)
        case "monthly": return cal.date(byAdding: .month,     value: 1,  to: base)
        case "weekdays":
            var next = base
            repeat {
                next = cal.date(byAdding: .day, value: 1, to: next) ?? next
            } while cal.isDateInWeekend(next)
            return next
        default: return nil
        }
    }
}
