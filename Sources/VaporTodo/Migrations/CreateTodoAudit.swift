import Fluent

struct CreateTodoAudit: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("todo_audits")
            .id()
            .field("todo_id", .uuid, .required)
            .foreignKey("todo_id", references: "todos", "id", onDelete: .cascade)
            .field("user_id", .uuid)
            .foreignKey("user_id", references: "users", "id", onDelete: .setNull)
            .field("field_name", .string, .required)
            .field("old_value", .string)
            .field("new_value", .string)
            .field("changed_at", .datetime, .required)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("todo_audits").delete()
    }
}
