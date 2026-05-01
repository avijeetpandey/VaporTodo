import Vapor
import Fluent
import SQLKit
import Foundation

private struct FTSRow: Decodable {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let description: String?
    let parentId: UUID?
    let dueDate: Date?
    let recurrenceRule: String?
    let createdAt: Date?
    let updatedAt: Date?
    let rank: Float

    enum CodingKeys: String, CodingKey {
        case id, title, description, rank
        case isCompleted = "is_completed"
        case parentId = "parent_id"
        case dueDate = "due_date"
        case recurrenceRule = "recurrence_rule"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

private struct CountRow: Decodable {
    let count: Int
}

struct FluentTodoRepository: TodoRepository {
    let db: any Database

    func find(id: UUID) async throws -> Todo? {
        try await Todo.find(id, on: db)
    }

    func list(req: Request) async throws -> Page<Todo> {
        try await Todo.query(on: db)
            .sort(\.$createdAt, .descending)
            .paginate(for: req)
    }

    func search(title: String, req: Request) async throws -> Page<Todo> {
        try await Todo.query(on: db)
            .filter(\.$title, .custom("ILIKE"), "%\(title)%")
            .sort(\.$createdAt, .descending)
            .paginate(for: req)
    }

    func save(_ todo: Todo) async throws {
        try await todo.save(on: db)
    }

    func update(_ todo: Todo) async throws {
        try await todo.update(on: db)
    }

    func delete(_ todo: Todo) async throws {
        try await todo.delete(on: db)
    }

    func listSubtasks(parentID: UUID) async throws -> [Todo] {
        try await Todo.query(on: db)
            .filter(\.$parent.$id == parentID)
            .sort(\.$createdAt, .descending)
            .all()
    }

    func addDependency(todoID: UUID, dependsOnID: UUID) async throws {
        let dep = TodoDependency(todoID: todoID, dependsOnID: dependsOnID)
        try await dep.save(on: db)
    }

    func removeDependency(todoID: UUID, dependsOnID: UUID) async throws {
        try await TodoDependency.query(on: db)
            .filter(\.$todo.$id == todoID)
            .filter(\.$dependsOn.$id == dependsOnID)
            .delete()
    }

    func listDependencies(todoID: UUID) async throws -> [Todo] {
        guard let todo = try await Todo.find(todoID, on: db) else { return [] }
        return try await todo.$dependencies.get(on: db)
    }

    func wouldCreateCycle(todoID: UUID, dependsOnID: UUID) async throws -> Bool {
        guard let sql = db as? any SQLDatabase else {
            throw Abort(.internalServerError, reason: "Database does not support raw SQL.")
        }
        let result = try await sql.raw("""
            WITH RECURSIVE transitive(id) AS (
                SELECT depends_on_id FROM todo_dependencies WHERE todo_id = \(bind: dependsOnID)
                UNION ALL
                SELECT d.depends_on_id FROM todo_dependencies d
                JOIN transitive t ON d.todo_id = t.id
            )
            SELECT COUNT(*)::int AS count FROM transitive WHERE id = \(bind: todoID)
            """).first(decoding: CountRow.self)
        return (result?.count ?? 0) > 0
    }

    func searchFullText(query: String, page: Int, per: Int) async throws -> Page<FTSHit> {
        guard let sql = db as? any SQLDatabase else {
            throw Abort(.internalServerError, reason: "Database does not support raw SQL.")
        }
        let countResult = try await sql.raw("""
            SELECT COUNT(*)::int AS count FROM todos
            WHERE search_vector @@ websearch_to_tsquery('english', \(bind: query))
            """).first(decoding: CountRow.self)
        let total = countResult?.count ?? 0

        let offset = (page - 1) * per
        let rows = try await sql.raw("""
            SELECT id, title, is_completed, description, parent_id, due_date, recurrence_rule,
                   created_at, updated_at,
                   ts_rank(search_vector, websearch_to_tsquery('english', \(bind: query)))::float4 AS rank
            FROM todos
            WHERE search_vector @@ websearch_to_tsquery('english', \(bind: query))
            ORDER BY rank DESC
            LIMIT \(bind: per) OFFSET \(bind: offset)
            """).all(decoding: FTSRow.self)

        let hits = rows.map { row in
            FTSHit(
                todo: TodoResponse(
                    id: row.id,
                    title: row.title,
                    isCompleted: row.isCompleted,
                    description: row.description,
                    parentId: row.parentId,
                    dueDate: row.dueDate,
                    recurrenceRule: row.recurrenceRule,
                    createdAt: row.createdAt,
                    updatedAt: row.updatedAt
                ),
                rank: row.rank
            )
        }
        return Page(items: hits, metadata: .init(page: page, per: per, total: total))
    }

    func recordAudit(_ audit: TodoAudit) async throws {
        try await audit.save(on: db)
    }

    func listAuditTrail(todoID: UUID) async throws -> [TodoAudit] {
        try await TodoAudit.query(on: db)
            .filter(\.$todo.$id == todoID)
            .sort(\.$changedAt, .descending)
            .all()
    }
}

extension Request {
    var todos: any TodoRepository {
        FluentTodoRepository(db: self.db)
    }
}
