import Vapor

struct ExportJobResponse: Content {
    let jobID: String
    let message: String
}
