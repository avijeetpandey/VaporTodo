import Vapor
import JWT
import Fluent
import Foundation

struct AuthService: Sendable {
    let users: any UserRepository

    func register(req: Request) async throws -> UserResponse {
        try RegisterUserRequest.validate(content: req)
        let body = try req.content.decode(RegisterUserRequest.self)

        if try await users.find(username: body.username) != nil {
            throw Abort(.conflict, reason: "Username already taken.")
        }
        if try await users.find(email: body.email) != nil {
            throw Abort(.conflict, reason: "Email already registered.")
        }

        let hash = try Bcrypt.hash(body.password)
        let user = User(name: body.name, username: body.username, email: body.email, passwordHash: hash)
        try await users.create(user)
        return try user.toResponse()
    }

    func login(req: Request) async throws -> LoginResponse {
        try LoginUserRequest.validate(content: req)
        let body = try req.content.decode(LoginUserRequest.self)

        guard
            let user = try await users.find(username: body.username),
            try Bcrypt.verify(body.password, created: user.passwordHash)
        else {
            throw Abort(.unauthorized, reason: "Invalid username or password.")
        }

        guard let id = user.id else {
            throw Abort(.internalServerError)
        }

        let payload = UserPayload(
            subject: SubjectClaim(value: id.uuidString),
            expiration: ExpirationClaim(value: Date().addingTimeInterval(60 * 60 * 24))
        )

        let token = try req.jwt.sign(payload)
        return LoginResponse(token: token, user: try user.toResponse())
    }
}

extension Request {
    var authService: AuthService {
        AuthService(users: self.users)
    }
}
