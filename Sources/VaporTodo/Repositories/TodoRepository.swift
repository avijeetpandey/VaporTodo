import Vapor
import Fluent

protocol TodoRepository: Sendable {
    func find(id: UUID) async throws -> Todo?
    func list(req: Request) async throws -> Page<Todo>
    func search(title: String, req: Request) async throws -> Page<Todo>
    func save(_ todo: Todo) async throws
    func update(_ todo: Todo) async throws
    func delete(_ todo: Todo) async throws
    func listSubtasks(parentID: UUID) async throws -> [Todo]
    func addDependency(todoID: UUID, dependsOnID: UUID) async throws
    func removeDependency(todoID: UUID, dependsOnID: UUID) async throws
    func listDependencies(todoID: UUID) async throws -> [Todo]
    func wouldCreateCycle(todoID: UUID, dependsOnID: UUID) async throws -> Bool
    func searchFullText(query: String, page: Int, per: Int) async throws -> Page<FTSHit>
    func recordAudit(_ audit: TodoAudit) async throws
    func listAuditTrail(todoID: UUID) async throws -> [TodoAudit]
}
