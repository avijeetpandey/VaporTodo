import Vapor

struct FTSHit: Content {
    let todo: TodoResponse
    let rank: Float
}
