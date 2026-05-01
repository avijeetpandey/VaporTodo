import Vapor
import Foundation

struct CreateTodoRequest: Content {
    let title: String
    let isCompleted: Bool?
    let description: String?
    let parentId: UUID?
    let dueDate: Date?
    let recurrenceRule: String?
    let dependsOnIds: [UUID]?

    init(
        title: String,
        isCompleted: Bool? = nil,
        description: String? = nil,
        parentId: UUID? = nil,
        dueDate: Date? = nil,
        recurrenceRule: String? = nil,
        dependsOnIds: [UUID]? = nil
    ) {
        self.title = title
        self.isCompleted = isCompleted
        self.description = description
        self.parentId = parentId
        self.dueDate = dueDate
        self.recurrenceRule = recurrenceRule
        self.dependsOnIds = dependsOnIds
    }
}

extension CreateTodoRequest: Validatable {
    static func validations(_ validations: inout Validations) {
        validations.add("title", as: String.self, is: !.empty && .count(1...500))
    }
}
