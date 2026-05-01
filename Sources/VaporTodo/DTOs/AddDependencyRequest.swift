import Vapor

struct AddDependencyRequest: Content {
    let dependsOnId: UUID
}
