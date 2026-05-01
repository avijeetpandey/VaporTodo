import NIOSSL
import Fluent
import FluentPostgresDriver
import Vapor
import JWT
import Queues
import QueuesRedisDriver

public func configure(_ app: Application) async throws {
    let jwtSecret = Environment.get("JWT_SECRET") ?? "vapor-todo-jwt-secret-change-in-production"
    app.jwt.signers.use(.hs256(key: jwtSecret))

    app.middleware.use(APIErrorMiddleware())

    app.databases.use(DatabaseConfigurationFactory.postgres(configuration: .init(
        hostname: Environment.get("DATABASE_HOST") ?? "localhost",
        port: Environment.get("DATABASE_PORT").flatMap(Int.init(_:)) ?? SQLPostgresConfiguration.ianaPortNumber,
        username: Environment.get("DATABASE_USERNAME") ?? "vapor_username",
        password: Environment.get("DATABASE_PASSWORD") ?? "vapor_password",
        database: Environment.get("DATABASE_NAME") ?? "vapor_database",
        tls: .prefer(try .init(configuration: .clientDefault)))
    ), as: .psql)

    app.migrations.add(CreateUser())
    app.migrations.add(CreateTodo())
    app.migrations.add(AddTodoAdvancedFields())
    app.migrations.add(CreateTodoDependency())
    app.migrations.add(CreateTodoAudit())
    try await app.autoMigrate()

    // Queues: use Redis when REDIS_URL is configured, otherwise no persistent driver
    if let redisURL = Environment.get("REDIS_URL") {
        try app.queues.use(.redis(url: redisURL))
    }
    app.queues.add(RecurringTodoJob())
    app.queues.add(TodoExportJob())
    // Scheduled jobs are registered directly via schedule() — no separate add() call needed
    app.queues.schedule(DueDateReminderJob()).hourly().at(0)

    // Kafka: wire up real emitter when KAFKA_BOOTSTRAP_BROKER is set, otherwise no-op
    if let kafkaBroker = Environment.get("KAFKA_BOOTSTRAP_BROKER") {
        let topic = Environment.get("KAFKA_TOPIC") ?? "todo-events"
        let emitter = try KafkaTodoEventEmitter.make(
            bootstrapBroker: kafkaBroker,
            topic: topic,
            logger: app.logger
        )
        app.todoEventEmitter = emitter
        app.logger.info("Kafka emitter configured — broker: \(kafkaBroker), topic: \(topic)")
    }

    try routes(app)
}
