import Vapor
import Fluent

struct FluentUserRepository: UserRepository {
    let db: any Database

    func create(_ user: User) async throws {
        try await user.save(on: db)
    }

    func find(id: UUID) async throws -> User? {
        try await User.find(id, on: db)
    }

    func find(username: String) async throws -> User? {
        try await User.query(on: db).filter(\.$username == username).first()
    }

    func find(email: String) async throws -> User? {
        try await User.query(on: db).filter(\.$email == email).first()
    }
}

extension Request {
    var users: any UserRepository {
        FluentUserRepository(db: self.db)
    }
}
