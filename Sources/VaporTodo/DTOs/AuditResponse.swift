import Vapor
import Foundation

struct AuditResponse: Content {
    let id: UUID
    let fieldName: String
    let oldValue: String?
    let newValue: String?
    let changedAt: Date
    let userId: UUID?
}

extension TodoAudit {
    func toResponse() throws -> AuditResponse {
        guard let id = self.id else {
            throw Abort(.internalServerError, reason: "Audit is missing an ID.")
        }
        return AuditResponse(
            id: id,
            fieldName: self.fieldName,
            oldValue: self.oldValue,
            newValue: self.newValue,
            changedAt: self.changedAt,
            userId: self.$user.id
        )
    }
}
