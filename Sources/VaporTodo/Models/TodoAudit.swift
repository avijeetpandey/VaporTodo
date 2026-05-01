import Fluent
import Foundation

final class TodoAudit: Model, @unchecked Sendable {
    static let schema = "todo_audits"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "todo_id")
    var todo: Todo

    @OptionalParent(key: "user_id")
    var user: User?

    @Field(key: "field_name")
    var fieldName: String

    @OptionalField(key: "old_value")
    var oldValue: String?

    @OptionalField(key: "new_value")
    var newValue: String?

    @Field(key: "changed_at")
    var changedAt: Date

    init() {}

    init(id: UUID? = nil, todoID: UUID, userID: UUID?, fieldName: String, oldValue: String?, newValue: String?) {
        self.id = id
        self.$todo.id = todoID
        self.$user.id = userID
        self.fieldName = fieldName
        self.oldValue = oldValue
        self.newValue = newValue
        self.changedAt = Date()
    }
}
