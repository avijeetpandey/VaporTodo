@testable import VaporTodo
import VaporTesting
import Testing
import Fluent
import Vapor
import Queues

// MARK: - Helpers

private let testUser = (
    name: "Test User",
    username: "testuser",
    email: "test@example.com",
    password: "password123"
)

@Suite("VaporTodo API Tests", .serialized)
struct VaporTodoTests {

    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            let driver = TestQueuesDriver()
            app.testQueueDriver = driver
            app.queues.use(custom: driver)
            try await test(app)
            try await app.autoRevert()
        } catch {
            try? await app.autoRevert()
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// Registers the shared test user and returns the bearer token from login.
    private func makeAuthToken(app: Application) async throws -> String {
        let reg = RegisterUserRequest(
            name: testUser.name,
            username: testUser.username,
            email: testUser.email,
            password: testUser.password
        )
        try await app.testing().test(
            .POST, "register",
            beforeRequest: { req in try req.content.encode(reg) }
        )

        var token = ""
        try await app.testing().test(
            .POST, "login",
            beforeRequest: { req in
                try req.content.encode(
                    LoginUserRequest(username: testUser.username, password: testUser.password)
                )
            },
            afterResponse: { res async throws in
                let body = try res.content.decode(APIResponse<LoginResponse>.self)
                token = try #require(body.data).token
            }
        )
        return token
    }

    // MARK: - Auth: Register

    @Test("POST /register with valid data creates user and returns UserResponse")
    func registerSuccess() async throws {
        try await withApp { app in
            let body = RegisterUserRequest(
                name: "Alice", username: "alice", email: "alice@example.com", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<UserResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.username == "alice")
                    #expect(r.data?.email == "alice@example.com")
                }
            )
        }
    }

    @Test("POST /register with duplicate username returns 409")
    func registerDuplicateUsername() async throws {
        try await withApp { app in
            let body = RegisterUserRequest(
                name: "Alice", username: "alice", email: "alice@example.com", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(body) }
            )
            let duplicate = RegisterUserRequest(
                name: "Alice 2", username: "alice", email: "alice2@example.com", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(duplicate) },
                afterResponse: { res async throws in
                    #expect(res.status == .conflict)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("POST /register with duplicate email returns 409")
    func registerDuplicateEmail() async throws {
        try await withApp { app in
            let body = RegisterUserRequest(
                name: "Alice", username: "alice", email: "alice@example.com", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(body) }
            )
            let duplicate = RegisterUserRequest(
                name: "Alice 2", username: "alice2", email: "alice@example.com", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(duplicate) },
                afterResponse: { res async throws in
                    #expect(res.status == .conflict)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("POST /register with invalid email returns 400")
    func registerInvalidEmail() async throws {
        try await withApp { app in
            let body = RegisterUserRequest(
                name: "Bob", username: "bob", email: "not-an-email", password: "securepass"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("POST /register with short password returns 400")
    func registerShortPassword() async throws {
        try await withApp { app in
            let body = RegisterUserRequest(
                name: "Bob", username: "bob", email: "bob@example.com", password: "short"
            )
            try await app.testing().test(
                .POST, "register",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async in
                    #expect(res.status == .badRequest)
                }
            )
        }
    }

    // MARK: - Auth: Login

    @Test("POST /login with valid credentials returns token and user")
    func loginSuccess() async throws {
        try await withApp { app in
            _ = try await makeAuthToken(app: app)

            try await app.testing().test(
                .POST, "login",
                beforeRequest: { req in
                    try req.content.encode(
                        LoginUserRequest(username: testUser.username, password: testUser.password)
                    )
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<LoginResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.token.isEmpty == false)
                    #expect(r.data?.user.username == testUser.username)
                }
            )
        }
    }

    @Test("POST /login with wrong password returns 401")
    func loginWrongPassword() async throws {
        try await withApp { app in
            _ = try await makeAuthToken(app: app)

            try await app.testing().test(
                .POST, "login",
                beforeRequest: { req in
                    try req.content.encode(
                        LoginUserRequest(username: testUser.username, password: "wrongpassword")
                    )
                },
                afterResponse: { res async throws in
                    #expect(res.status == .unauthorized)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("POST /login with unknown username returns 401")
    func loginUnknownUser() async throws {
        try await withApp { app in
            try await app.testing().test(
                .POST, "login",
                beforeRequest: { req in
                    try req.content.encode(LoginUserRequest(username: "nobody", password: "pass1234"))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .unauthorized)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    // MARK: - Auth Guard

    @Test("GET /todos without token returns 401")
    func todosRequiresAuth() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "todos") { res async throws in
                #expect(res.status == .unauthorized)
                let r = try res.content.decode(APIResponse<Empty>.self)
                #expect(r.isError == true)
            }
        }
    }

    @Test("POST /todos without token returns 401")
    func createTodoRequiresAuth() async throws {
        try await withApp { app in
            let body = CreateTodoRequest(title: "Unauthorized")
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in try req.content.encode(body) },
                afterResponse: { res async throws in
                    #expect(res.status == .unauthorized)
                }
            )
        }
    }

    // MARK: - Todos: Create

    @Test("POST /todos with valid token creates todo and returns 201")
    func createTodo() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let body = CreateTodoRequest(title: "Buy groceries")

            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.title == "Buy groceries")
                    #expect(r.data?.isCompleted == false)
                    let count = try await Todo.query(on: app.db).count()
                    #expect(count == 1)
                }
            )
        }
    }

    @Test("POST /todos with isCompleted: true persists the field")
    func createTodoCompleted() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let body = CreateTodoRequest(title: "Already done", isCompleted: true)

            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.data?.isCompleted == true)
                }
            )
        }
    }

    @Test("POST /todos with empty title returns 400")
    func createTodoEmptyTitle() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let body = CreateTodoRequest(title: "")

            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    // MARK: - Todos: List

    @Test("GET /todos returns paginated APIResponse with all todos")
    func getAllTodos() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "Beta", isCompleted: true),
                Todo(title: "Gamma", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(
                .GET, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<TodoResponse>>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.items.count == 3)
                    #expect(r.data?.metadata.total == 3)
                }
            )
        }
    }

    @Test("GET /todos?page=1&per=2 returns correct slice and total")
    func getAllTodosPaginated() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "Beta", isCompleted: false),
                Todo(title: "Gamma", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(
                .GET, "todos?page=1&per=2",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<TodoResponse>>.self)
                    #expect(r.data?.items.count == 2)
                    #expect(r.data?.metadata.total == 3)
                    #expect(r.data?.metadata.page == 1)
                    #expect(r.data?.metadata.per == 2)
                }
            )
        }
    }

    @Test("GET /todos returns empty list when no todos exist")
    func getAllTodosEmpty() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)

            try await app.testing().test(
                .GET, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<TodoResponse>>.self)
                    #expect(r.data?.items.isEmpty == true)
                    #expect(r.data?.metadata.total == 0)
                }
            )
        }
    }

    // MARK: - Todos: Search

    @Test("GET /todos/search?title=al returns case-insensitive ILIKE matches")
    func searchTodos() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todos = [
                Todo(title: "Alpha", isCompleted: false),
                Todo(title: "ALPHABET", isCompleted: false),
                Todo(title: "Beta", isCompleted: false),
            ]
            try await todos.create(on: app.db)

            try await app.testing().test(
                .GET, "todos/search?title=al",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<TodoResponse>>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.metadata.total == 2)
                    let titles = r.data?.items.map(\.title).sorted() ?? []
                    #expect(titles == ["ALPHABET", "Alpha"])
                }
            )
        }
    }

    @Test("GET /todos/search returns empty page when no matches")
    func searchTodosNoMatch() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todo = Todo(title: "Buy milk", isCompleted: false)
            try await todo.save(on: app.db)

            try await app.testing().test(
                .GET, "todos/search?title=zzz",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<TodoResponse>>.self)
                    #expect(r.data?.items.isEmpty == true)
                }
            )
        }
    }

    @Test("GET /todos/search without title param returns 400")
    func searchTodosMissingTitle() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)

            try await app.testing().test(
                .GET, "todos/search",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("GET /todos/search?title= (blank) returns 400")
    func searchTodosBlankTitle() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)

            try await app.testing().test(
                .GET, "todos/search?title=",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async in
                    #expect(res.status == .badRequest)
                }
            )
        }
    }

    // MARK: - Todos: Update

    @Test("PATCH /todos/:id updates both title and isCompleted")
    func updateTodo() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todo = Todo(title: "Original", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(title: "Updated", isCompleted: true)
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.title == "Updated")
                    #expect(r.data?.isCompleted == true)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with only isCompleted leaves title unchanged")
    func updateTodoPartial() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todo = Todo(title: "Keep this title", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(isCompleted: true)
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.data?.title == "Keep this title")
                    #expect(r.data?.isCompleted == true)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with empty title returns 400")
    func updateTodoEmptyTitle() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todo = Todo(title: "Valid title", isCompleted: false)
            try await todo.save(on: app.db)

            let body = UpdateTodoRequest(title: "")
            try await app.testing().test(
                .PATCH, "todos/\(todo.requireID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("PATCH /todos/:id with nonexistent ID returns 404")
    func updateTodoNotFound() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let body = UpdateTodoRequest(title: "Ghost")

            try await app.testing().test(
                .PATCH, "todos/\(UUID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .notFound)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    // MARK: - Todos: Delete

    @Test("DELETE /todos/:id removes record, returns 200 with success message")
    func deleteTodo() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let todo = Todo(title: "To be deleted", isCompleted: false)
            try await todo.save(on: app.db)

            try await app.testing().test(
                .DELETE, "todos/\(todo.requireID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == false)
                    let found = try await Todo.find(todo.id, on: app.db)
                    #expect(found == nil)
                }
            )
        }
    }

    @Test("DELETE /todos/:id with nonexistent ID returns 404")
    func deleteTodoNotFound() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)

            try await app.testing().test(
                .DELETE, "todos/\(UUID())",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .notFound)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    // MARK: - Phase 1: Description & Subtasks

    @Test("POST /todos with description stores and returns it")
    func createTodoWithDescription() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            let body = CreateTodoRequest(title: "Project plan", description: "Outline the Q3 roadmap")
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(body)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.description == "Outline the Q3 roadmap")
                }
            )
        }
    }

    @Test("POST /todos with parentId links subtask; GET /todos/:id/subtasks returns it")
    func subtaskCreationAndListing() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var parentID: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Parent Task"))
                },
                afterResponse: { res async throws in
                    parentID = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let pid = try #require(parentID)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Child Task", parentId: pid))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .created)
                    let r = try res.content.decode(APIResponse<TodoResponse>.self)
                    #expect(r.data?.parentId == pid)
                }
            )
            try await app.testing().test(
                .GET, "todos/\(pid)/subtasks",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<[TodoResponse]>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.count == 1)
                    #expect(r.data?.first?.title == "Child Task")
                }
            )
        }
    }

    // MARK: - Phase 1: DAG Dependencies

    @Test("POST /todos/:id/dependencies adds edge; GET returns it")
    func addAndListDependencies() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var idA: UUID?
            var idB: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task A"))
                },
                afterResponse: { res async throws in
                    idA = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task B"))
                },
                afterResponse: { res async throws in
                    idB = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let a = try #require(idA)
            let b = try #require(idB)
            try await app.testing().test(
                .POST, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(AddDependencyRequest(dependsOnId: b))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == false)
                }
            )
            try await app.testing().test(
                .GET, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<[TodoResponse]>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.count == 1)
                    #expect(r.data?.first?.id == b)
                }
            )
        }
    }

    @Test("Adding a back-edge that would form a cycle returns 409")
    func cycleDetection() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var idA: UUID?
            var idB: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task A"))
                },
                afterResponse: { res async throws in
                    idA = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task B"))
                },
                afterResponse: { res async throws in
                    idB = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let a = try #require(idA)
            let b = try #require(idB)
            // A → B
            try await app.testing().test(
                .POST, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(AddDependencyRequest(dependsOnId: b))
                },
                afterResponse: { _ in }
            )
            // B → A (creates cycle)
            try await app.testing().test(
                .POST, "todos/\(b)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(AddDependencyRequest(dependsOnId: a))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .conflict)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("Self-dependency returns 400")
    func selfDependency() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var idA: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Self Ref"))
                },
                afterResponse: { res async throws in
                    idA = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let a = try #require(idA)
            try await app.testing().test(
                .POST, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(AddDependencyRequest(dependsOnId: a))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    @Test("DELETE /todos/:id/dependencies/:depID removes the edge")
    func removeDependency() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var idA: UUID?
            var idB: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task A"))
                },
                afterResponse: { res async throws in
                    idA = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Task B"))
                },
                afterResponse: { res async throws in
                    idB = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let a = try #require(idA)
            let b = try #require(idB)
            try await app.testing().test(
                .POST, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(AddDependencyRequest(dependsOnId: b))
                },
                afterResponse: { _ in }
            )
            try await app.testing().test(
                .DELETE, "todos/\(a)/dependencies/\(b)",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == false)
                }
            )
            try await app.testing().test(
                .GET, "todos/\(a)/dependencies",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    let r = try res.content.decode(APIResponse<[TodoResponse]>.self)
                    #expect(r.data?.count == 0)
                }
            )
        }
    }

    // MARK: - Phase 1: Full-Text Search

    @Test("GET /todos/fts?q=<term> returns ranked FTS hits")
    func fullTextSearch() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Machine learning research", description: "Study neural networks"))
                },
                afterResponse: { _ in }
            )
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Grocery shopping"))
                },
                afterResponse: { _ in }
            )
            try await app.testing().test(
                .GET, "todos/fts?q=machine+learning",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<Page<FTSHit>>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.items.count == 1)
                    #expect(r.data?.items.first?.todo.title == "Machine learning research")
                    let rank = try #require(r.data?.items.first?.rank)
                    #expect(rank > 0)
                }
            )
        }
    }

    @Test("GET /todos/fts without q param returns 400")
    func ftsMissingParam() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            try await app.testing().test(
                .GET, "todos/fts",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .badRequest)
                    let r = try res.content.decode(APIResponse<Empty>.self)
                    #expect(r.isError == true)
                }
            )
        }
    }

    // MARK: - Phase 1: Audit Trail

    @Test("Creating and updating a todo generates audit entries for each field")
    func auditTrail() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var todoID: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Audited task"))
                },
                afterResponse: { res async throws in
                    todoID = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let id = try #require(todoID)
            try await app.testing().test(
                .PATCH, "todos/\(id)",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(UpdateTodoRequest(title: "Renamed task", isCompleted: true))
                },
                afterResponse: { _ in }
            )
            try await app.testing().test(
                .GET, "todos/\(id)/audit",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                    let r = try res.content.decode(APIResponse<[AuditResponse]>.self)
                    #expect(r.isError == false)
                    let audits = try #require(r.data)
                    // created + title change + isCompleted change = 3 entries
                    #expect(audits.count == 3)
                    let fields = Set(audits.map { $0.fieldName })
                    #expect(fields.contains("created"))
                    #expect(fields.contains("title"))
                    #expect(fields.contains("isCompleted"))
                }
            )
        }
    }

    // MARK: - Phase 2: Kafka Event Emission

    @Test("Creating a todo emits a 'todo.created' event")
    func createTodoEmitsEvent() async throws {
        try await withApp { app in
            let mock = MockEventEmitter()
            app.todoEventEmitter = mock
            let token = try await makeAuthToken(app: app)
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Event test"))
                },
                afterResponse: { _ in }
            )
            let events = await mock.events
            #expect(events.count == 1)
            #expect(events.first?.eventType == .created)
            #expect(events.first?.title == "Event test")
        }
    }

    @Test("Updating a todo emits a 'todo.updated' event")
    func updateTodoEmitsEvent() async throws {
        try await withApp { app in
            let mock = MockEventEmitter()
            app.todoEventEmitter = mock
            let token = try await makeAuthToken(app: app)
            var todoID: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Before update"))
                },
                afterResponse: { res async throws in
                    todoID = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let id = try #require(todoID)
            // Reset captured events so we only observe the update
            await mock.clear()
            try await app.testing().test(
                .PATCH, "todos/\(id)",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(UpdateTodoRequest(title: "After update"))
                },
                afterResponse: { _ in }
            )
            let events = await mock.events
            #expect(events.count == 1)
            #expect(events.first?.eventType == .updated)
        }
    }

    @Test("Deleting a todo emits a 'todo.deleted' event")
    func deleteTodoEmitsEvent() async throws {
        try await withApp { app in
            let mock = MockEventEmitter()
            app.todoEventEmitter = mock
            let token = try await makeAuthToken(app: app)
            var todoID: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "To delete"))
                },
                afterResponse: { res async throws in
                    todoID = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let id = try #require(todoID)
            await mock.clear()
            try await app.testing().test(
                .DELETE, "todos/\(id)",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { _ in }
            )
            let events = await mock.events
            #expect(events.count == 1)
            #expect(events.first?.eventType == .deleted)
        }
    }

    // MARK: - Phase 2: Recurring Todos

    @Test("RecurringTodoJob.createNextTodo produces next daily occurrence")
    func recurringTodoDailyJob() async throws {
        try await withApp { app in
            let repo = FluentTodoRepository(db: app.db)
            let baseDate = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
            let todo = Todo(title: "Daily standup", isCompleted: true, dueDate: baseDate, recurrenceRule: "daily")
            try await repo.save(todo)

            let next = try await RecurringTodoJob.createNextTodo(fromID: todo.id!, repository: repo)
            let created = try #require(next)
            #expect(created.title == "Daily standup")
            #expect(created.isCompleted == false)
            #expect(created.recurrenceRule == "daily")
            let expectedDue = Calendar.current.date(byAdding: .day, value: 1, to: baseDate)!
            let diff = abs(created.dueDate!.timeIntervalSince(expectedDue))
            #expect(diff < 1.0)
        }
    }

    @Test("RecurringTodoJob.createNextTodo returns nil when todo has no recurrence rule")
    func recurringTodoNoRule() async throws {
        try await withApp { app in
            let repo = FluentTodoRepository(db: app.db)
            let todo = Todo(title: "One-shot task", isCompleted: true)
            try await repo.save(todo)

            let next = try await RecurringTodoJob.createNextTodo(fromID: todo.id!, repository: repo)
            #expect(next == nil)
        }
    }

    @Test("Completing a recurring todo dispatches RecurringTodoJob to the queue")
    func completingRecurringTodoDispatchesJob() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            var todoID: UUID?
            try await app.testing().test(
                .POST, "todos",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(CreateTodoRequest(title: "Weekly review", recurrenceRule: "weekly"))
                },
                afterResponse: { res async throws in
                    todoID = try res.content.decode(APIResponse<TodoResponse>.self).data?.id
                }
            )
            let id = try #require(todoID)
            try await app.testing().test(
                .PATCH, "todos/\(id)",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                    try req.content.encode(UpdateTodoRequest(isCompleted: true))
                },
                afterResponse: { res async throws in
                    #expect(res.status == .ok)
                }
            )
            // Verify job was enqueued using the test queue driver
            let dispatched = app.testQueueDriver!.storage.dispatched
            let recurringJobs = dispatched.filter { $0.jobName == RecurringTodoJob.name }
            #expect(recurringJobs.count == 1)
        }
    }

    // MARK: - Phase 2: Export Job

    @Test("POST /todos/export returns 202 with a job ID")
    func exportEndpointQueuesJob() async throws {
        try await withApp { app in
            let token = try await makeAuthToken(app: app)
            try await app.testing().test(
                .POST, "todos/export",
                beforeRequest: { req in
                    req.headers.bearerAuthorization = BearerAuthorization(token: token)
                },
                afterResponse: { res async throws in
                    #expect(res.status == .accepted)
                    let r = try res.content.decode(APIResponse<ExportJobResponse>.self)
                    #expect(r.isError == false)
                    #expect(r.data?.jobID.isEmpty == false)
                }
            )
            // Verify the export job was enqueued
            let dispatched = app.testQueueDriver!.storage.dispatched
            let exportJobs = dispatched.filter { $0.jobName == TodoExportJob.name }
            #expect(exportJobs.count == 1)
        }
    }
}

// MARK: - Test Queue Infrastructure

final class TestJobStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var _dispatched: [JobData] = []

    var dispatched: [JobData] {
        lock.lock(); defer { lock.unlock() }
        return _dispatched
    }

    func record(_ job: JobData) {
        lock.lock(); defer { lock.unlock() }
        _dispatched.append(job)
    }
}

final class TestQueue: Queue, @unchecked Sendable {
    let context: QueueContext
    let storage: TestJobStorage
    private var pending: [String: JobData] = [:]

    init(context: QueueContext, storage: TestJobStorage) {
        self.context = context
        self.storage = storage
    }

    func get(_ id: JobIdentifier) -> EventLoopFuture<JobData> {
        if let data = pending[id.string] {
            return context.eventLoop.makeSucceededFuture(data)
        }
        return context.eventLoop.makeFailedFuture(Abort(.notFound))
    }

    func set(_ id: JobIdentifier, to data: JobData) -> EventLoopFuture<Void> {
        pending[id.string] = data
        storage.record(data)
        return context.eventLoop.makeSucceededVoidFuture()
    }

    func clear(_ id: JobIdentifier) -> EventLoopFuture<Void> {
        pending.removeValue(forKey: id.string)
        return context.eventLoop.makeSucceededVoidFuture()
    }

    func pop() -> EventLoopFuture<JobIdentifier?> {
        context.eventLoop.makeSucceededFuture(nil)
    }

    func push(_ id: JobIdentifier) -> EventLoopFuture<Void> {
        context.eventLoop.makeSucceededVoidFuture()
    }
}

final class TestQueuesDriver: QueuesDriver, @unchecked Sendable {
    let storage = TestJobStorage()

    func makeQueue(with context: QueueContext) -> any Queue {
        TestQueue(context: context, storage: storage)
    }

    func shutdown() {}
}

extension Application {
    private struct TestQueuesDriverKey: StorageKey {
        typealias Value = TestQueuesDriver
    }

    var testQueueDriver: TestQueuesDriver? {
        get { storage[TestQueuesDriverKey.self] }
        set { storage[TestQueuesDriverKey.self] = newValue }
    }
}

// MARK: - Test Helpers

private actor MockEventEmitter: TodoEventEmitter {
    private(set) var events: [TodoEvent] = []

    func emit(_ event: TodoEvent) async throws {
        events.append(event)
    }

    func clear() {
        events.removeAll()
    }
}
