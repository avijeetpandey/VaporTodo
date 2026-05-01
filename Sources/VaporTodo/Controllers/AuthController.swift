import Vapor

struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.post("register", use: self.register)
        routes.post("login", use: self.login)
    }

    @Sendable
    func register(req: Request) async throws -> APIResponse<UserResponse> {
        let user = try await req.authService.register(req: req)
        return APIResponse(isError: false, message: "Success", data: user)
    }

    @Sendable
    func login(req: Request) async throws -> APIResponse<LoginResponse> {
        let loginResponse = try await req.authService.login(req: req)
        return APIResponse(isError: false, message: "Success", data: loginResponse)
    }
}