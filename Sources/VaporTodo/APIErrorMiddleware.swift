import Vapor

struct APIErrorMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch {
            let status: HTTPResponseStatus
            let reason: String
            let headers: HTTPHeaders

            if let abort = error as? any AbortError {
                reason = abort.reason
                status = abort.status
                headers = abort.headers
            } else {
                reason = String(describing: error)
                status = .internalServerError
                headers = [:]
            }

            let errorResponse = APIResponse<Empty>(isError: true, message: reason, data: nil)
            let response = Response(status: status, headers: headers)
            try response.content.encode(errorResponse)
            return response
        }
    }
}
