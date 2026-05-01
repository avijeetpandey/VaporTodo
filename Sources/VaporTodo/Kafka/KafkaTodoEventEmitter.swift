import Vapor
import Foundation
import Kafka

// librdkafka is bundled as C source in swift-kafka-client — no system install required.
// Start Kafka via Docker:  docker compose up kafka
// Required env var:        KAFKA_BOOTSTRAP_BROKER=localhost:9094   (host) or kafka:9092 (Docker)
// Optional env var:        KAFKA_TOPIC=todo-events

final class KafkaTodoEventEmitter: TodoEventEmitter, @unchecked Sendable {
    private let producer: KafkaProducer
    private let topic: String
    private let encoder: JSONEncoder

    private init(producer: KafkaProducer, topic: String) {
        self.producer = producer
        self.topic = topic
        self.encoder = {
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            return e
        }()
    }

    /// Parses "host:port" into a `KafkaConfiguration.BrokerAddress`.
    /// Falls back to port 9092 when the port component is absent or invalid.
    private static func parseBrokerAddress(_ broker: String) -> KafkaConfiguration.BrokerAddress {
        let parts = broker.split(separator: ":", maxSplits: 1)
        let host = String(parts[0])
        let port = parts.count > 1 ? Int(parts[1]) ?? 9092 : 9092
        return KafkaConfiguration.BrokerAddress(host: host, port: port)
    }

    /// Creates a fire-and-forget producer. Messages are buffered in rdkafka's
    /// internal queue and dispatched by its background thread; delivery is not
    /// confirmed at the Swift level. Use `makeProducerWithEvents` if you need
    /// per-message acknowledgement.
    static func make(
        bootstrapBroker: String,
        topic: String = "todo-events",
        logger: Logger
    ) throws -> KafkaTodoEventEmitter {
        let address = parseBrokerAddress(bootstrapBroker)
        let config = KafkaProducerConfiguration(bootstrapBrokerAddresses: [address])
        let producer = try KafkaProducer(configuration: config, logger: logger)
        return KafkaTodoEventEmitter(producer: producer, topic: topic)
    }

    func emit(_ event: TodoEvent) async throws {
        let payload = try encoder.encode(event)
        let value = String(decoding: payload, as: UTF8.self)
        _ = try producer.send(
            KafkaProducerMessage(
                topic: topic,
                key: event.todoID.uuidString,
                value: value
            )
        )
    }
}
