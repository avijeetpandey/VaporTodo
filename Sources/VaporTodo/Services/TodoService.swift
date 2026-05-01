import Vapor
import Foundation
import Fluent
import Queues

struct TodoService: Sendable {
    let repository: any TodoRepository

    func listTodos(req: Request) async throws -> Page<TodoResponse> {
        let page = try await repository.list(req: req)
        return try page.map { try $0.toResponse() }
    }

    func searchTodos(req: Request) async throws -> Page<TodoResponse> {
        guard let title = req.query[String.self, at: "title"], !title.isEmpty else {
            throw Abort(.badRequest, reason: "Query parameter 'title' is required and must not be empty.")
        }
        let page = try await repository.search(title: title, req: req)
        return try page.map { try $0.toResponse() }
    }

    func createTodo(req: Request) async throws -> TodoResponse {
        try CreateTodoRequest.validate(content: req)
        let body = try req.content.decode(CreateTodoRequest.self)
        let userID = extractUserID(from: req)

        if let parentId = body.parentId {
            guard (try await repository.find(id: parentId)) != nil else {
                throw Abort(.badRequest, reason: "Parent todo not found.")
            }
        }

        let todo = Todo(
            title: body.title,
            isCompleted: body.isCompleted ?? false,
            description: body.description,
            parentID: body.parentId,
            dueDate: body.dueDate,
            recurrenceRule: body.recurrenceRule
        )
        try await repository.save(todo)

        let todoID = todo.id!
        let audit = TodoAudit(todoID: todoID, userID: userID, fieldName: "created", oldValue: nil, newValue: todo.title)
        try await repository.recordAudit(audit)

        if let dependsOnIds = body.dependsOnIds {
            for dependsOnId in dependsOnIds {
                guard dependsOnId != todoID else {
                    throw Abort(.badRequest, reason: "A todo cannot depend on itself.")
                }
                if try await repository.wouldCreateCycle(todoID: todoID, dependsOnID: dependsOnId) {
                    throw Abort(.conflict, reason: "Adding dependency on \(dependsOnId) would create a cycle.")
                }
                try await repository.addDependency(todoID: todoID, dependsOnID: dependsOnId)
            }
        }

        let response = try todo.toResponse()
        try await req.todoEventEmitter.emit(TodoEvent(
            eventType: .created,
            todoID: todoID,
            title: todo.title,
            isCompleted: todo.isCompleted,
            description: todo.description
        ))
        return response
    }

    func updateTodo(id: UUID, req: Request) async throws -> TodoResponse {
        guard let todo = try await repository.find(id: id) else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let body = try req.content.decode(UpdateTodoRequest.self)
        let userID = extractUserID(from: req)
        var audits: [TodoAudit] = []

        if let title = body.title {
            guard !title.isEmpty else {
                throw Abort(.badRequest, reason: "title must not be empty.")
            }
            audits.append(TodoAudit(todoID: id, userID: userID, fieldName: "title", oldValue: todo.title, newValue: title))
            todo.title = title
        }
        if let isCompleted = body.isCompleted {
            audits.append(TodoAudit(todoID: id, userID: userID, fieldName: "isCompleted", oldValue: String(todo.isCompleted), newValue: String(isCompleted)))
            todo.isCompleted = isCompleted
        }
        if let description = body.description {
            audits.append(TodoAudit(todoID: id, userID: userID, fieldName: "description", oldValue: todo.description, newValue: description))
            todo.description = description
        }
        if let dueDate = body.dueDate {
            let formatter = ISO8601DateFormatter()
            audits.append(TodoAudit(todoID: id, userID: userID, fieldName: "dueDate", oldValue: todo.dueDate.map { formatter.string(from: $0) }, newValue: formatter.string(from: dueDate)))
            todo.dueDate = dueDate
        }
        if let recurrenceRule = body.recurrenceRule {
            audits.append(TodoAudit(todoID: id, userID: userID, fieldName: "recurrenceRule", oldValue: todo.recurrenceRule, newValue: recurrenceRule))
            todo.recurrenceRule = recurrenceRule
        }

        try await repository.update(todo)
        for audit in audits {
            try await repository.recordAudit(audit)
        }

        // Dispatch recurring job if the todo was just completed and has a recurrence rule
        if body.isCompleted == true, todo.recurrenceRule != nil {
            try await req.queue.dispatch(
                RecurringTodoJob.self,
                RecurringTodoPayload(todoID: id.uuidString)
            )
        }

        let response = try todo.toResponse()
        try await req.todoEventEmitter.emit(TodoEvent(
            eventType: .updated,
            todoID: id,
            title: todo.title,
            isCompleted: todo.isCompleted,
            description: todo.description
        ))
        return response
    }

    func deleteTodo(id: UUID, req: Request) async throws {
        guard let todo = try await repository.find(id: id) else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let title = todo.title
        try await repository.delete(todo)
        try await req.todoEventEmitter.emit(TodoEvent(eventType: .deleted, todoID: id, title: title))
    }

    func listSubtasks(id: UUID) async throws -> [TodoResponse] {
        guard (try await repository.find(id: id)) != nil else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let subtasks = try await repository.listSubtasks(parentID: id)
        return try subtasks.map { try $0.toResponse() }
    }

    func addDependency(id: UUID, req: Request) async throws {
        guard (try await repository.find(id: id)) != nil else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let body = try req.content.decode(AddDependencyRequest.self)
        guard id != body.dependsOnId else {
            throw Abort(.badRequest, reason: "A todo cannot depend on itself.")
        }
        guard (try await repository.find(id: body.dependsOnId)) != nil else {
            throw Abort(.badRequest, reason: "Dependency target todo not found.")
        }
        if try await repository.wouldCreateCycle(todoID: id, dependsOnID: body.dependsOnId) {
            throw Abort(.conflict, reason: "Adding this dependency would create a cycle.")
        }
        try await repository.addDependency(todoID: id, dependsOnID: body.dependsOnId)
        try await req.todoEventEmitter.emit(TodoEvent(eventType: .dependencyAdded, todoID: id))
    }

    func removeDependency(id: UUID, dependsOnId: UUID, req: Request) async throws {
        guard (try await repository.find(id: id)) != nil else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        try await repository.removeDependency(todoID: id, dependsOnID: dependsOnId)
        try await req.todoEventEmitter.emit(TodoEvent(eventType: .dependencyRemoved, todoID: id))
    }

    func listDependencies(id: UUID) async throws -> [TodoResponse] {
        guard (try await repository.find(id: id)) != nil else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let deps = try await repository.listDependencies(todoID: id)
        return try deps.map { try $0.toResponse() }
    }

    func searchFullText(req: Request) async throws -> Page<FTSHit> {
        guard let query = req.query[String.self, at: "q"], !query.isEmpty else {
            throw Abort(.badRequest, reason: "Query parameter 'q' is required and must not be empty.")
        }
        let pageNum = max(1, req.query[Int.self, at: "page"] ?? 1)
        let per = min(100, max(1, req.query[Int.self, at: "per"] ?? 20))
        return try await repository.searchFullText(query: query, page: pageNum, per: per)
    }

    func listAuditTrail(id: UUID) async throws -> [AuditResponse] {
        guard (try await repository.find(id: id)) != nil else {
            throw Abort(.notFound, reason: "Todo not found.")
        }
        let audits = try await repository.listAuditTrail(todoID: id)
        return try audits.map { try $0.toResponse() }
    }

    private func extractUserID(from req: Request) -> UUID? {
        (try? req.auth.require(UserPayload.self)).flatMap { UUID($0.subject.value) }
    }
}

extension Request {
    var todoService: TodoService {
        TodoService(repository: self.todos)
    }
}
