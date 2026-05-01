import Fluent
import Foundation

final class TodoDependency: Model, @unchecked Sendable {
    static let schema = "todo_dependencies"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "todo_id")
    var todo: Todo

    @Parent(key: "depends_on_id")
    var dependsOn: Todo

    init() {}

    init(id: UUID? = nil, todoID: UUID, dependsOnID: UUID) {
        self.id = id
        self.$todo.id = todoID
        self.$dependsOn.id = dependsOnID
    }
}
