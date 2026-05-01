import Fluent
import SQLKit

struct AddTodoAdvancedFields: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("todos")
            .field("description", .string)
            .field("parent_id", .uuid)
            .foreignKey("parent_id", references: "todos", "id", onDelete: .setNull)
            .field("due_date", .datetime)
            .field("recurrence_rule", .string)
            .update()

        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("""
            ALTER TABLE todos
            ADD COLUMN search_vector tsvector
            GENERATED ALWAYS AS (
                to_tsvector('english',
                    coalesce(title, '') || ' ' || coalesce(description, ''))
            ) STORED
            """).run()
        try await sql.raw("""
            CREATE INDEX todos_search_vector_gin_idx ON todos USING GIN (search_vector)
            """).run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("DROP INDEX IF EXISTS todos_search_vector_gin_idx").run()
        try await sql.raw("ALTER TABLE todos DROP COLUMN IF EXISTS search_vector").run()
        try await sql.raw("ALTER TABLE todos DROP COLUMN IF EXISTS recurrence_rule").run()
        try await sql.raw("ALTER TABLE todos DROP COLUMN IF EXISTS due_date").run()
        try await sql.raw("ALTER TABLE todos DROP COLUMN IF EXISTS parent_id CASCADE").run()
        try await sql.raw("ALTER TABLE todos DROP COLUMN IF EXISTS description").run()
    }
}
