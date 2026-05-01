import Vapor

struct RegisterUserRequest: Content {
    let name: String
    let username: String
    let email: String
    let password: String
}

extension RegisterUserRequest: Validatable {
    static func validations(_ validations: inout Validations) {
        validations.add("name", as: String.self, is: !.empty && .count(1...100))
        validations.add("username", as: String.self, is: !.empty && .count(3...50) && .alphanumeric)
        validations.add("email", as: String.self, is: .email)
        validations.add("password", as: String.self, is: !.empty && .count(8...))
    }
}
