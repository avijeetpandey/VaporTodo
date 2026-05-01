import Fluent

struct CreateTodoDependency: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("todo_dependencies")
            .id()
            .field("todo_id", .uuid, .required)
            .foreignKey("todo_id", references: "todos", "id", onDelete: .cascade)
            .field("depends_on_id", .uuid, .required)
            .foreignKey("depends_on_id", references: "todos", "id", onDelete: .cascade)
            .unique(on: "todo_id", "depends_on_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("todo_dependencies").delete()
    }
}
