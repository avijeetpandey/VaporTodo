import Fluent
import Foundation

final class Todo: Model, @unchecked Sendable {
    static let schema = "todos"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "title")
    var title: String

    @Field(key: "is_completed")
    var isCompleted: Bool

    @OptionalField(key: "description")
    var description: String?

    @OptionalParent(key: "parent_id")
    var parent: Todo?

    @Children(for: \Todo.$parent)
    var subtasks: [Todo]

    @OptionalField(key: "due_date")
    var dueDate: Date?

    @OptionalField(key: "recurrence_rule")
    var recurrenceRule: String?

    @Siblings(through: TodoDependency.self, from: \.$todo, to: \.$dependsOn)
    var dependencies: [Todo]

    @Siblings(through: TodoDependency.self, from: \.$dependsOn, to: \.$todo)
    var dependents: [Todo]

    @Children(for: \TodoAudit.$todo)
    var audits: [TodoAudit]

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        title: String,
        isCompleted: Bool = false,
        description: String? = nil,
        parentID: UUID? = nil,
        dueDate: Date? = nil,
        recurrenceRule: String? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.description = description
        self.$parent.id = parentID
        self.dueDate = dueDate
        self.recurrenceRule = recurrenceRule
    }
}
