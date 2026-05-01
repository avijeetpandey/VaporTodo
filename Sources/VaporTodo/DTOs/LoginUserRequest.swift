import Vapor

struct LoginUserRequest: Content {
    let username: String
    let password: String
}

extension LoginUserRequest: Validatable {
    static func validations(_ validations: inout Validations) {
        validations.add("username", as: String.self, is: !.empty)
        validations.add("password", as: String.self, is: !.empty)
    }
}
