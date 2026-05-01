@testable import VaporTodo
import VaporTesting
import Testing
import Fluent
import Vapor

@Suite("Todo API Tests", .serialized)
struct VaporTodoTests {

    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await test(app)
            try await app.autoRevert()
        } catch {
            try? await app.autoRevert()
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    // MARK: - Baseline

    @Test("GET /hello returns 200 and correct body")
    func helloWorld() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "hello") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string == "Hello, world!")
            }
        }
    }

    // MARK: - Create

    @Test("POST /todos with valid body returns 201 and persists todo")
    func createTodo() async throws {
        try await withApp { app in
            let body = CreateTodoRequest(title: "Buy groceries", isCompleted: nil)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let response = try res.content.decode(TodoResponse.self)
                    #expect(response.title == "Buy groceries")
                    #expect(response.isCompleted == false)
                    let count = try await Todo.query(on: app.db).count()
                    #expect(count == 1)
                }
            )
        }
    }

    @Test("POST /todos with isCompleted: true persists the field")
    func createTodoCompleted() async throws {
        try await withApp { app in
            let body = CreateTodoRequest(title: "Already done", isCompleted: true)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let response = try res.content.decode(TodoResponse.self)
                    #expect(response.isCompleted == true)
                }
            )
        }
    }

    @Test("POST /todos with empty title returns 422")
    func createTodoEmptyTitle() async throws {
        try await withApp { app in
            let body = CreateTodoRequest(title: "", isCompleted: nil)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async in
                    #expect(res.status == .badRequest)
                }
            )
        }
    }

    // MARK: - List (Paginated)

    @Test("GET /todos returns all todos with pagination metadata")
    func getAllTodos() async throws {
        try await withApp { app in
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "Beta", isCompleted: true),
                Todo(title: "Gamma", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(.GET, "todos") { res async throws in
                #expect(res.status == .ok)
                let page = try res.content.decode(Page<TodoResponse>.self)
                #expect(page.items.count == 3)
                #expect(page.metadata.total == 3)
            }
        }
    }

    @Test("GET /todos?page=1&per=2 returns correct slice and total")
    func getAllTodosPaginated() async throws {
        try await withApp { app in
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "Beta", isCompleted: false),
                Todo(title: "Gamma", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(.GET, "todos?page=1&per=2") { res async throws in
                #expect(res.status == .ok)
                let page = try res.content.decode(Page<TodoResponse>.self)
                #expect(page.items.count == 2)
                #expect(page.metadata.total == 3)
                #expect(page.metadata.page == 1)
                #expect(page.metadata.per == 2)
            }
        }
    }

    @Test("GET /todos returns empty list when no todos exist")
    func getAllTodosEmpty() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "todos") { res async throws in
                #expect(res.status == .ok)
                let page = try res.content.decode(Page<TodoResponse>.self)
                #expect(page.items.isEmpty)
                #expect(page.metadata.total == 0)
            }
        }
    }

    // MARK: - Search

    @Test("GET /todos/search?title=al returns case-insensitive matches")
    func searchTodos() async throws {
        try await withApp { app in
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "ALPHABET", isCompleted: false),
                Todo(title: "Beta", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(.GET, "todos/search?title=al") { res async throws in
                #expect(res.status == .ok)
                let page = try res.content.decode(Page<TodoResponse>.self)
                #expect(page.metadata.total == 2)
                let titles = page.items.map(\.title).sorted()
                #expect(titles == ["ALPHABET", "Alpha"])
            }
        }
    }

    @Test("GET /todos/search returns empty page when no matches")
    func searchTodosNoMatch() async throws {
        try await withApp { app in
            let todo = Todo(title: "Buy milk", isCompleted: false)
            try await todo.save(on: app.db)

            try await app.testing().test(.GET, "todos/search?title=zzz") { res async throws in
                #expect(res.status == .ok)
                let page = try res.content.decode(Page<TodoResponse>.self)
                #expect(page.items.isEmpty)
                #expect(page.metadata.total == 0)
            }
        }
    }

    @Test("GET /todos/search without title query param returns 400")
    func searchTodosMissingTitle() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "todos/search") { res async in
                #expect(res.status == .badRequest)
            }
        }
    }

    @Test("GET /todos/search?title= (blank) returns 400")
    func searchTodosBlankTitle() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "todos/search?title=") { res async in
                #expect(res.status == .badRequest)
            }
        }
    }

    // MARK: - Update

    @Test("PATCH /todos/:id updates title and isCompleted")
    func updateTodo() async throws {
        try await withApp { app in
            let todo = Todo(title: "Original title", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(title: "Updated title", isCompleted: true)
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let response = try res.content.decode(TodoResponse.self)
                    #expect(response.title == "Updated title")
                    #expect(response.isCompleted == true)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with only isCompleted updates just that field")
    func updateTodoPartial() async throws {
        try await withApp { app in
            let todo = Todo(title: "Keep this title", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(title: nil, isCompleted: true)
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let response = try res.content.decode(TodoResponse.self)
                    #expect(response.title == "Keep this title")
                    #expect(response.isCompleted == true)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with empty title returns 400")
    func updateTodoEmptyTitle() async throws {
        try await withApp { app in
            let todo = Todo(title: "Valid title", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(title: "", isCompleted: nil)
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async in
                    #expect(res.status == .badRequest)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with nonexistent ID returns 404")
    func updateTodoNotFound() async throws {
        try await withApp { app in
            let body = UpdateTodoRequest(title: "Doesn't matter", isCompleted: nil)
            try await app.testing().test(
                .PATCH, "todos/\(UUID())",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async in
                    #expect(res.status == .notFound)
                }
            )
        }
    }

    // MARK: - Delete

    @Test("DELETE /todos/:id removes the record and returns 204")
    func deleteTodo() async throws {
        try await withApp { app in
            let todo = Todo(title: "To be deleted", isCompleted: false)
            try await todo.save(on: app.db)

            try await app.testing().test(
                .DELETE, "todos/\(todo.requireID())",
                afterResponse: { res async throws in
                    #expect(res.status == .noContent)
                    let found = try await Todo.find(todo.id, on: app.db)
                    #expect(found == nil)
                }
            )
        }
    }

    @Test("DELETE /todos/:id with nonexistent ID returns 404")
    func deleteTodoNotFound() async throws {
        try await withApp { app in
            try await app.testing().test(.DELETE, "todos/\(UUID())") { res async in
                #expect(res.status == .notFound)
            }
        }
    }
}
