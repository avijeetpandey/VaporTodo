import Vapor
import Fluent
import JWT
import Queues

struct TodoController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let protected = routes.grouped(UserPayload.authenticator(), UserPayload.guardMiddleware())
        let todos = protected.grouped("todos")
        todos.get(use: self.index)
        todos.get("search", use: self.search)
        todos.get("fts", use: self.fts)
        todos.post(use: self.create)
        todos.post("export", use: self.exportTodos)
        todos.group(":todoID") { todo in
            todo.patch(use: self.update)
            todo.delete(use: self.delete)
            todo.get("subtasks", use: self.subtasks)
            todo.get("dependencies", use: self.getDependencies)
            todo.post("dependencies", use: self.addDependency)
            todo.delete("dependencies", ":dependencyID", use: self.removeDependency)
            todo.get("audit", use: self.auditTrail)
        }
    }

    @Sendable
    func index(req: Request) async throws -> APIResponse<Page<TodoResponse>> {
        let page = try await req.todoService.listTodos(req: req)
        return APIResponse(isError: false, message: "Success", data: page)
    }

    @Sendable
    func search(req: Request) async throws -> APIResponse<Page<TodoResponse>> {
        let page = try await req.todoService.searchTodos(req: req)
        return APIResponse(isError: false, message: "Success", data: page)
    }

    @Sendable
    func fts(req: Request) async throws -> APIResponse<Page<FTSHit>> {
        let page = try await req.todoService.searchFullText(req: req)
        return APIResponse(isError: false, message: "Success", data: page)
    }

    @Sendable
    func create(req: Request) async throws -> Response {
        let todo = try await req.todoService.createTodo(req: req)
        let response = APIResponse(isError: false, message: "Success", data: todo)
        return try await response.encodeResponse(status: .created, for: req)
    }

    @Sendable
    func update(req: Request) async throws -> APIResponse<TodoResponse> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        let todo = try await req.todoService.updateTodo(id: id, req: req)
        return APIResponse(isError: false, message: "Success", data: todo)
    }

    @Sendable
    func delete(req: Request) async throws -> APIResponse<Empty> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        try await req.todoService.deleteTodo(id: id, req: req)
        return APIResponse(isError: false, message: "Success", data: nil)
    }

    @Sendable
    func exportTodos(req: Request) async throws -> Response {
        let jobID = JobIdentifier()
        try await req.queue.dispatch(
            TodoExportJob.self,
            TodoExportPayload(requestID: jobID.string),
            id: jobID
        )
        let data = ExportJobResponse(jobID: jobID.string, message: "Export queued. Results will be written to the server's temp directory.")
        let response = APIResponse(isError: false, message: "Accepted", data: data)
        return try await response.encodeResponse(status: .accepted, for: req)
    }

    @Sendable
    func subtasks(req: Request) async throws -> APIResponse<[TodoResponse]> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        let list = try await req.todoService.listSubtasks(id: id)
        return APIResponse(isError: false, message: "Success", data: list)
    }

    @Sendable
    func getDependencies(req: Request) async throws -> APIResponse<[TodoResponse]> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        let deps = try await req.todoService.listDependencies(id: id)
        return APIResponse(isError: false, message: "Success", data: deps)
    }

    @Sendable
    func addDependency(req: Request) async throws -> APIResponse<Empty> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        try await req.todoService.addDependency(id: id, req: req)
        return APIResponse(isError: false, message: "Dependency added.", data: nil)
    }

    @Sendable
    func removeDependency(req: Request) async throws -> APIResponse<Empty> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        guard let dependencyID = req.parameters.get("dependencyID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid dependency UUID.")
        }
        try await req.todoService.removeDependency(id: id, dependsOnId: dependencyID, req: req)
        return APIResponse(isError: false, message: "Dependency removed.", data: nil)
    }

    @Sendable
    func auditTrail(req: Request) async throws -> APIResponse<[AuditResponse]> {
        guard let id = req.parameters.get("todoID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid UUID.")
        }
        let audits = try await req.todoService.listAuditTrail(id: id)
        return APIResponse(isError: false, message: "Success", data: audits)
    }
}
