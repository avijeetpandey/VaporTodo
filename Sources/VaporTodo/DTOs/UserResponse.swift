import Vapor

struct UserResponse: Content {
    let id: UUID
    let name: String
    let username: String
    let email: String
}

extension User {
    func toResponse() throws -> UserResponse {
        guard let id = self.id else {
            throw Abort(.internalServerError)
        }
        return UserResponse(id: id, name: self.name, username: self.username, email: self.email)
    }
}
