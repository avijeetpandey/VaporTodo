import Vapor

protocol UserRepository: Sendable {
    func create(_ user: User) async throws
    func find(id: UUID) async throws -> User?
    func find(username: String) async throws -> User?
    func find(email: String) async throws -> User?
}
