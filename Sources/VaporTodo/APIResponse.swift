import Vapor

struct APIResponse<T: Content>: Content, @unchecked Sendable {
    let isError: Bool
    let message: String
    let data: T?
}