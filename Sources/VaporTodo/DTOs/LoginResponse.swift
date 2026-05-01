import Vapor

struct LoginResponse: Content {
    let token: String
    let user: UserResponse
}
