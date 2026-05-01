import Vapor

protocol TodoEventEmitter: Sendable {
    func emit(_ event: TodoEvent) async throws
}

struct NoOpTodoEventEmitter: TodoEventEmitter {
    func emit(_ event: TodoEvent) async throws {}
}

extension Application {
    private struct TodoEventEmitterKey: StorageKey {
        typealias Value = any TodoEventEmitter
    }

    var todoEventEmitter: any TodoEventEmitter {
        get { storage[TodoEventEmitterKey.self] ?? NoOpTodoEventEmitter() }
        set { storage[TodoEventEmitterKey.self] = newValue }
    }
}

extension Request {
    var todoEventEmitter: any TodoEventEmitter {
        application.todoEventEmitter
    }
}
