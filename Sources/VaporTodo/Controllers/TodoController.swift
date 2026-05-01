import Fluent
import Vapor

struct TodoController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let todos = routes.grouped("todos")
        todos.get(use: self.index)
        todos.get("search", use: self.search)
        todos.post(use: self.create)
        todos.group(":todoID") { todo in
            todo.patch(use: self.update)
            todo.delete(use: self.delete)
        }
    }

    @Sendable
    func index(req: Request) async throws -> Page<TodoResponse> {
        let page = try await Todo.query(on: req.db)
            .sort(\.$createdAt, .descending)
            .paginate(for: req)
        return try page.map { try $0.toResponse() }
    }

    @Sendable
    func search(req: Request) async throws -> Page<TodoResponse> {
        guard let title = req.query[String.self, at: "title"], !title.isEmpty else {
            throw Abort(.badRequest, reason: "Query parameter 'title' is required and must not be empty.")
        }
        let page = try await Todo.query(on: req.db)
            .filter(\.$title, .custom("ILIKE"), "%\(title)%")
            .sort(\.$createdAt, .descending)
            .paginate(for: req)
        return try page.map { try $0.toResponse() }
    }

    @Sendable
    func create(req: Request) async throws -> Response {
        try CreateTodoRequest.validate(content: req)
        let body = try req.content.decode(CreateTodoRequest.self)
        let todo = Todo(title: body.title, isCompleted: body.isCompleted ?? false)
        try await todo.save(on: req.db)
        return try await todo.toResponse().encodeResponse(status: .created, for: req)
    }

    @Sendable
    func update(req: Request) async throws -> TodoResponse {
        guard let todo = try await Todo.find(req.parameters.get("todoID"), on: req.db) else {
            throw Abort(.notFound)
        }
        let body = try req.content.decode(UpdateTodoRequest.self)
        if let title = body.title {
            guard !title.isEmpty else {
                throw Abort(.badRequest, reason: "title must not be empty.")
            }
            todo.title = title
        }
        if let isCompleted = body.isCompleted {
            todo.isCompleted = isCompleted
        }
        try await todo.update(on: req.db)
        return try todo.toResponse()
    }

    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        guard let todo = try await Todo.find(req.parameters.get("todoID"), on: req.db) else {
            throw Abort(.notFound)
        }
        try await todo.delete(on: req.db)
        return .noContent
    }
}
