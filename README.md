# VaporTodo

A production-ready Todo REST API built with **Vapor 4**, **Fluent ORM**, and **PostgreSQL**. Implements JWT authentication, full-text search, DAG-based task dependencies, audit trails, background job queues (Redis), and Kafka event streaming.

---

## Table of Contents

- [Stack](#stack)
- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Prerequisites](#prerequisites)
- [Environment Variables](#environment-variables)
- [Docker](#docker)
- [Running Locally](#running-locally)
- [Running Tests](#running-tests)
- [API Reference](#api-reference)
  - [Response Envelope](#response-envelope)
  - [Authentication](#authentication)
  - [Todos](#todos)
  - [Subtasks](#subtasks)
  - [Dependencies (DAG)](#dependencies-dag)
  - [Full-Text Search](#full-text-search)
  - [Audit Trail](#audit-trail)
  - [Export](#export)
- [Background Jobs](#background-jobs)
- [Kafka Events](#kafka-events)
- [Database Migrations](#database-migrations)
- [Error Responses](#error-responses)

---

## Stack

| Layer | Technology |
|---|---|
| Language | Swift 6.0 (strict concurrency) |
| Web framework | Vapor 4.115+ |
| ORM | Fluent 4 |
| Database | PostgreSQL 16 |
| Auth | JWT (HS256) + Bcrypt |
| Full-text search | PostgreSQL `tsvector` GIN index + `websearch_to_tsquery` |
| Background jobs | Vapor Queues 1.14 |
| Queue backend | Redis 7 (via QueuesRedisDriver) |
| Event streaming | Apache Kafka 3.7 (via swift-kafka-client 1.0-alpha) |
| Testing | Swift Testing framework + VaporTesting |

---

## Architecture

```
Request
  └── Middleware (APIErrorMiddleware, JWT guard)
        └── Controller  (decode & validate HTTP layer)
              └── Service  (business logic, audit, events)
                    └── Repository  (Fluent + raw SQLKit queries)
                          └── PostgreSQL
```

- **Controller** — thin HTTP layer; validates params, delegates to service, encodes response.
- **Service** — owns business rules: validation, audit recording, queue dispatch, Kafka emit.
- **Repository** — all DB access; protocol-based for testability.
- **APIResponse\<T\>** — every response is wrapped: `{ isError, message, data }`.

---

## Project Structure

```
Sources/VaporTodo/
├── configure.swift                    # Bootstrap: DB, JWT, migrations, queues, Kafka
├── routes.swift                       # Route registration
├── APIErrorMiddleware.swift           # Converts AbortError → APIResponse
├── APIResponse.swift                  # Generic response envelope
│
├── Controllers/
│   ├── AuthController.swift           # POST /register, POST /login
│   └── TodoController.swift          # All /todos/* routes
│
├── DTOs/
│   ├── AuthDTO.swift                  # Register/Login request & response structs
│   └── TodoDTO.swift                  # Todo request & response structs
│
├── Models/
│   ├── User.swift
│   ├── Todo.swift                     # + subtasks, dependencies, audit relations
│   ├── TodoDependency.swift           # DAG pivot table
│   └── TodoAudit.swift               # Audit log entries
│
├── Migrations/
│   ├── CreateUser.swift
│   ├── CreateTodo.swift
│   ├── AddTodoAdvancedFields.swift    # description, parentId, dueDate, recurrenceRule, tsvector
│   ├── CreateTodoDependency.swift
│   └── CreateTodoAudit.swift
│
├── Repositories/
│   ├── TodoRepository.swift           # Fluent + recursive CTE + FTS raw SQL
│   └── UserRepository.swift
│
├── Services/
│   ├── TodoService.swift
│   └── AuthService.swift
│
├── Jobs/
│   ├── RecurringTodoJob.swift         # Creates next occurrence when a recurring todo completes
│   ├── DueDateReminderJob.swift       # Scheduled hourly: logs todos due in next 24 h
│   └── TodoExportJob.swift           # Async export: writes JSON to /tmp/todo-exports/
│
└── Kafka/
    ├── TodoEvent.swift                # Event struct (created/updated/deleted/dependency*)
    └── TodoEventEmitter.swift         # Protocol + NoOp + KafkaTodoEventEmitter

Tests/VaporTodoTests/
└── VaporTodoTests.swift               # 42 integration tests (all green)
```

---

## Prerequisites

| Tool | Version |
|---|---|
| Swift | 6.0+ |
| Xcode | 16+ (macOS only) |
| Docker + Docker Compose | any recent |

> **No system libraries needed.** `librdkafka` is bundled as C source inside the `swift-kafka-client` package and compiled automatically with `swift build`.

---

## Environment Variables

| Variable | Default | Description |
|---|---|---|
| `DATABASE_HOST` | `localhost` | PostgreSQL host |
| `DATABASE_PORT` | `5432` | PostgreSQL port |
| `DATABASE_USERNAME` | `vapor_username` | PostgreSQL user |
| `DATABASE_PASSWORD` | `vapor_password` | PostgreSQL password |
| `DATABASE_NAME` | `vapor_database` | PostgreSQL database |
| `JWT_SECRET` | `vapor-todo-jwt-secret-change-in-production` | HS256 signing key |
| `REDIS_URL` | *(none — queues run in-memory)* | Redis connection URL e.g. `redis://localhost:6379` |
| `KAFKA_BOOTSTRAP_BROKER` | *(none — events are no-op)* | Kafka broker e.g. `localhost:9094` |
| `KAFKA_TOPIC` | `todo-events` | Kafka topic name |
| `LOG_LEVEL` | `debug` | Vapor log level (`debug` `info` `warning` `error`) |

---

## Docker

The compose file defines four services: `db`, `redis`, `kafka`, and `app`.

### Start all services

```bash
docker compose up
```

### Start infrastructure only (run the app locally)

```bash
docker compose up -d db redis kafka
```

### Start the full stack (app in container)

```bash
docker compose build
docker compose up app
```

### Run migrations

```bash
# Apply
docker compose run migrate

# Revert
docker compose run revert
```

### Stop everything

```bash
docker compose down          # keep volumes
docker compose down -v       # wipe all volumes (fresh DB/Redis/Kafka)
```

### Service connection details (from host machine)

| Service | Host | Port |
|---|---|---|
| PostgreSQL | `localhost` | `5432` |
| Redis | `localhost` | `6379` |
| Kafka (EXTERNAL listener) | `localhost` | `9094` |
| App (when using `docker compose up app`) | `localhost` | `9000` |

> When running services **inside** Docker (container-to-container), use `kafka:9092` as the broker address instead of `localhost:9094`.

---

## Running Locally

### 1. Start infrastructure

```bash
docker compose up -d db redis kafka
```

### 2. Run the server

Migrations run automatically on startup via `autoMigrate()`.

```bash
DATABASE_HOST=localhost \
DATABASE_PORT=5432 \
DATABASE_USERNAME=todo \
DATABASE_PASSWORD=todo \
DATABASE_NAME=todo \
REDIS_URL=redis://localhost:6379 \
KAFKA_BOOTSTRAP_BROKER=localhost:9094 \
swift run VaporTodo serve --hostname 0.0.0.0 --port 9000
```

The API is available at `http://localhost:9000`.

To run **without** Redis or Kafka (jobs run in-memory, events are no-op):

```bash
DATABASE_HOST=localhost \
DATABASE_PORT=5432 \
DATABASE_USERNAME=todo \
DATABASE_PASSWORD=todo \
DATABASE_NAME=todo \
swift run VaporTodo serve --hostname 0.0.0.0 --port 9000
```

---

## Running Tests

Tests are full integration tests against a live PostgreSQL instance. Each test migrates up, runs, then reverts automatically.

```bash
# Make sure the db container is running
docker compose up -d db

DATABASE_HOST=localhost \
DATABASE_PORT=5432 \
DATABASE_USERNAME=todo \
DATABASE_PASSWORD=todo \
DATABASE_NAME=todo \
swift test
```

Expected output:

```
Test run with 42 tests passed after 27.2 seconds.
```

---

## API Reference

### Base URL

```
http://localhost:9000
```

### Response Envelope

Every endpoint returns the same JSON wrapper:

```jsonc
{
  "isError": false,
  "message": "Success",
  "data": { /* payload */ }
}
```

On error:

```jsonc
{
  "isError": true,
  "message": "Human-readable reason",
  "data": null
}
```

---

## Authentication

All `/todos/*` endpoints require a `Bearer` token obtained from `/login`.

### POST /register

```bash
curl -s -X POST http://localhost:9000/register \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Alice",
    "username": "alice",
    "email": "alice@example.com",
    "password": "secret123"
  }' | jq
```

**Request fields**

| Field | Type | Rules |
|---|---|---|
| `name` | String | 1–100 characters |
| `username` | String | 3–50 characters, alphanumeric |
| `email` | String | valid email format |
| `password` | String | minimum 8 characters |

**Response** `200 OK`

```json
{
  "isError": false,
  "message": "Success",
  "data": {
    "id": "a1b2c3d4-...",
    "name": "Alice",
    "username": "alice",
    "email": "alice@example.com"
  }
}
```

---

### POST /login

```bash
curl -s -X POST http://localhost:9000/login \
  -H "Content-Type: application/json" \
  -d '{
    "username": "alice",
    "password": "secret123"
  }' | jq
```

**Response** `200 OK`

```json
{
  "isError": false,
  "message": "Success",
  "data": {
    "token": "eyJhbGci...",
    "user": {
      "id": "a1b2c3d4-...",
      "name": "Alice",
      "username": "alice",
      "email": "alice@example.com"
    }
  }
}
```

Save the token for all subsequent requests:

```bash
TOKEN=$(curl -s -X POST http://localhost:9000/login \
  -H "Content-Type: application/json" \
  -d '{"username":"alice","password":"secret123"}' \
  | jq -r '.data.token')
```

---

## Todos

### Todo object

```jsonc
{
  "id": "uuid",
  "title": "string",
  "isCompleted": false,
  "description": "string | null",
  "parentId": "uuid | null",       // set when this todo is a subtask
  "dueDate": "ISO 8601 | null",
  "recurrenceRule": "daily | weekly | monthly | weekdays | null",
  "createdAt": "ISO 8601",
  "updatedAt": "ISO 8601"
}
```

---

### GET /todos — List (paginated)

```bash
# Default (page 1, 10 per page)
curl -s http://localhost:9000/todos \
  -H "Authorization: Bearer $TOKEN" | jq

# Custom pagination
curl -s "http://localhost:9000/todos?page=2&per=5" \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Query params**

| Param | Type | Default |
|---|---|---|
| `page` | Int | `1` |
| `per` | Int | `10` |

**Response** `200 OK` — paginated

```json
{
  "isError": false,
  "message": "Success",
  "data": {
    "items": [ { "id": "...", "title": "Buy groceries", "isCompleted": false, "..." : "..." } ],
    "metadata": { "page": 1, "per": 10, "total": 42 }
  }
}
```

---

### POST /todos — Create

```bash
# Minimal
curl -s -X POST http://localhost:9000/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title": "Buy groceries"}' | jq

# Full payload
curl -s -X POST http://localhost:9000/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "title": "Weekly review",
    "description": "Review OKRs and plan next week",
    "dueDate": "2025-06-01T09:00:00Z",
    "recurrenceRule": "weekly",
    "isCompleted": false
  }' | jq

# As a subtask of an existing todo
curl -s -X POST http://localhost:9000/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "title": "Buy milk",
    "parentId": "<PARENT_UUID>"
  }' | jq

# With initial dependencies
curl -s -X POST http://localhost:9000/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "title": "Deploy to production",
    "dependsOnIds": ["<UUID_A>", "<UUID_B>"]
  }' | jq
```

**Request fields**

| Field | Type | Required | Notes |
|---|---|---|---|
| `title` | String | Yes | 1–500 characters |
| `isCompleted` | Bool | No | default `false` |
| `description` | String | No | |
| `parentId` | UUID | No | must exist; creates a subtask |
| `dueDate` | ISO 8601 String | No | |
| `recurrenceRule` | String | No | `daily` `weekly` `monthly` `weekdays` |
| `dependsOnIds` | [UUID] | No | cycle-checked; each must exist |

**Response** `201 Created`

---

### PATCH /todos/:id — Update (partial)

Only provided fields are changed; omitted fields are untouched. Every changed field is recorded in the audit trail.

```bash
# Mark complete
curl -s -X PATCH http://localhost:9000/todos/<UUID> \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"isCompleted": true}' | jq

# Rename
curl -s -X PATCH http://localhost:9000/todos/<UUID> \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title": "Buy organic groceries"}' | jq

# Set due date and recurrence
curl -s -X PATCH http://localhost:9000/todos/<UUID> \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "dueDate": "2025-07-01T08:00:00Z",
    "recurrenceRule": "monthly"
  }' | jq
```

> **Recurrence trigger:** when `isCompleted: true` is sent on a todo that has a `recurrenceRule`, a `RecurringTodoJob` is automatically dispatched to create the next occurrence.

**Response** `200 OK`

---

### DELETE /todos/:id — Delete

```bash
curl -s -X DELETE http://localhost:9000/todos/<UUID> \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `200 OK`

```json
{ "isError": false, "message": "Success", "data": null }
```

---

## Subtasks

A todo becomes a subtask by setting `parentId` on creation. Subtasks are full todo objects and support their own subtasks.

### GET /todos/:id/subtasks — List direct subtasks

```bash
curl -s http://localhost:9000/todos/<UUID>/subtasks \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `200 OK` — array of todo objects

```json
{
  "isError": false,
  "message": "Success",
  "data": [
    { "id": "...", "title": "Buy milk", "parentId": "<PARENT_UUID>", "..." : "..." }
  ]
}
```

---

## Dependencies (DAG)

Todos can depend on other todos, forming a Directed Acyclic Graph. The API prevents cycles using a recursive CTE in PostgreSQL.

### GET /todos/:id/dependencies — List what this todo depends on

```bash
curl -s http://localhost:9000/todos/<UUID>/dependencies \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `200 OK` — array of todo objects

---

### POST /todos/:id/dependencies — Add a dependency

```bash
curl -s -X POST http://localhost:9000/todos/<UUID>/dependencies \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"dependsOnId": "<OTHER_UUID>"}' | jq
```

**Errors**

| Status | Reason |
|---|---|
| `400 Bad Request` | Target todo not found, or self-dependency |
| `409 Conflict` | Adding this edge would create a cycle |

**Response** `200 OK`

```json
{ "isError": false, "message": "Dependency added.", "data": null }
```

---

### DELETE /todos/:id/dependencies/:dependencyId — Remove a dependency

```bash
curl -s -X DELETE \
  http://localhost:9000/todos/<UUID>/dependencies/<DEPENDENCY_UUID> \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `200 OK`

```json
{ "isError": false, "message": "Dependency removed.", "data": null }
```

---

## Full-Text Search

Uses PostgreSQL `tsvector` (a `GENERATED ALWAYS AS` computed column) with a GIN index. Scoring is via `ts_rank`.

### GET /todos/search — ILIKE title search

```bash
curl -s "http://localhost:9000/todos/search?title=grocery" \
  -H "Authorization: Bearer $TOKEN" | jq

# Paginated
curl -s "http://localhost:9000/todos/search?title=buy&page=1&per=5" \
  -H "Authorization: Bearer $TOKEN" | jq
```

| Param | Type | Required |
|---|---|---|
| `title` | String | Yes |
| `page` | Int | No (default 1) |
| `per` | Int | No (default 10) |

**Response** `200 OK` — paginated todo objects

---

### GET /todos/fts — Ranked full-text search

Searches both `title` and `description`. Supports `websearch_to_tsquery` syntax (`"exact phrase"`, `-exclude`, `OR`).

```bash
# Simple keyword
curl -s "http://localhost:9000/todos/fts?q=groceries" \
  -H "Authorization: Bearer $TOKEN" | jq

# Phrase search
curl -s "http://localhost:9000/todos/fts?q=\"weekly+review\"" \
  -H "Authorization: Bearer $TOKEN" | jq

# Exclude a term
curl -s "http://localhost:9000/todos/fts?q=review+-okr" \
  -H "Authorization: Bearer $TOKEN" | jq

# Paginated
curl -s "http://localhost:9000/todos/fts?q=deploy&page=1&per=20" \
  -H "Authorization: Bearer $TOKEN" | jq
```

| Param | Type | Required | Default |
|---|---|---|---|
| `q` | String | Yes | |
| `page` | Int | No | `1` |
| `per` | Int | No | `20` (max 100) |

**Response** `200 OK` — hits ranked by relevance

```json
{
  "isError": false,
  "message": "Success",
  "data": {
    "items": [
      {
        "todo": { "id": "...", "title": "Weekly review", "..." : "..." },
        "rank": 0.0759906
      }
    ],
    "metadata": { "page": 1, "per": 20, "total": 3 }
  }
}
```

---

## Audit Trail

Every field change made via `PATCH /todos/:id` is recorded with the old value, new value, timestamp, and the user who made the change.

### GET /todos/:id/audit

```bash
curl -s http://localhost:9000/todos/<UUID>/audit \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `200 OK`

```json
{
  "isError": false,
  "message": "Success",
  "data": [
    {
      "id": "...",
      "fieldName": "isCompleted",
      "oldValue": "false",
      "newValue": "true",
      "changedAt": "2025-06-01T10:30:00Z",
      "userId": "a1b2c3d4-..."
    },
    {
      "id": "...",
      "fieldName": "title",
      "oldValue": "Buy groceries",
      "newValue": "Buy organic groceries",
      "changedAt": "2025-06-01T09:15:00Z",
      "userId": "a1b2c3d4-..."
    }
  ]
}
```

---

## Export

### POST /todos/export — Async JSON export

Dispatches a background job that writes all todos to a JSON file in the server's temp directory (`/tmp/todo-exports/<jobId>.json`). Returns immediately with the job ID.

```bash
curl -s -X POST http://localhost:9000/todos/export \
  -H "Authorization: Bearer $TOKEN" | jq
```

**Response** `202 Accepted`

```json
{
  "isError": false,
  "message": "Accepted",
  "data": {
    "jobID": "B7D21DD3-8B8C-4904-973D-3D268081FBA7",
    "message": "Export queued. Results will be written to the server's temp directory."
  }
}
```

---

## Background Jobs

### RecurringTodoJob

**Trigger:** automatically dispatched when a todo with a `recurrenceRule` is marked `isCompleted: true`.

**Behaviour:** creates a new todo identical to the completed one but with `isCompleted: false` and the due date advanced by the rule:

| Rule | Advance by |
|---|---|
| `daily` | 1 day |
| `weekly` | 1 week |
| `monthly` | 1 month |
| `weekdays` | Next Monday–Friday |

---

### DueDateReminderJob

**Trigger:** scheduled — runs every hour at :00.

**Behaviour:** queries all incomplete todos with `dueDate` in the next 24 hours and logs a reminder for each. Extend `DueDateReminderJob.run()` to send push notifications or emails.

---

### TodoExportJob

**Trigger:** `POST /todos/export`.

**Behaviour:** fetches all todos, JSON-encodes them (pretty-printed, ISO 8601 dates), and writes to `/tmp/todo-exports/<jobID>.json`.

---

### Running the Queue Worker

When Redis is configured, start a dedicated worker process alongside the server:

```bash
# Worker process (separate terminal)
DATABASE_HOST=localhost \
DATABASE_PORT=5432 \
DATABASE_USERNAME=todo \
DATABASE_PASSWORD=todo \
DATABASE_NAME=todo \
REDIS_URL=redis://localhost:6379 \
swift run VaporTodo queues
```

Without Redis, jobs execute in an in-process in-memory driver (useful for development, not recommended for production).

---

## Kafka Events

When `KAFKA_BOOTSTRAP_BROKER` is set, the app publishes events to the `todo-events` topic (or `$KAFKA_TOPIC`) on every mutation. Without the env var, a no-op emitter is used — the app runs normally without Kafka.

### Event schema

```jsonc
{
  "eventType": "todo.created",   // see types below
  "todoID": "uuid",
  "occurredAt": "ISO 8601",
  "title": "string | null",
  "isCompleted": "bool | null",
  "description": "string | null"
}
```

### Event types

| `eventType` | Fired when |
|---|---|
| `todo.created` | `POST /todos` |
| `todo.updated` | `PATCH /todos/:id` |
| `todo.deleted` | `DELETE /todos/:id` |
| `todo.dependency.added` | `POST /todos/:id/dependencies` |
| `todo.dependency.removed` | `DELETE /todos/:id/dependencies/:id` |

### Consuming events with kafkacat

```bash
# Install kafkacat (kcat)
brew install kcat   # macOS
apt install kafkacat  # Debian/Ubuntu

# Tail the topic from the beginning
kcat -b localhost:9094 -t todo-events -C -o beginning | jq

# Show only created events
kcat -b localhost:9094 -t todo-events -C -o beginning \
  | jq 'select(.eventType == "todo.created")'
```

---

## Database Migrations

Migrations run automatically on startup. To manage them manually:

```bash
# Apply pending migrations
swift run VaporTodo migrate

# Revert all migrations
swift run VaporTodo migrate --revert --yes
```

Via Docker Compose:

```bash
docker compose run migrate      # apply
docker compose run revert       # revert
```

### Migration history

| Migration | Table(s) | Notes |
|---|---|---|
| `CreateUser` | `users` | |
| `CreateTodo` | `todos` | title, isCompleted, timestamps |
| `AddTodoAdvancedFields` | `todos` | description, parentId, dueDate, recurrenceRule, tsvector GIN |
| `CreateTodoDependency` | `todo_dependencies` | DAG pivot; unique constraint; cascade delete |
| `CreateTodoAudit` | `todo_audits` | field change log |

---

## Error Responses

All errors use the standard envelope:

```json
{
  "isError": true,
  "message": "Human-readable reason",
  "data": null
}
```

| Status | Condition |
|---|---|
| `400 Bad Request` | Validation failed, blank search query, self-dependency, parent not found |
| `401 Unauthorized` | Missing or expired JWT token |
| `404 Not Found` | Todo with given ID does not exist |
| `409 Conflict` | Dependency would create a cycle |
| `500 Internal Server Error` | Unexpected server-side failure |

---

## Quick End-to-End Walkthrough

```bash
BASE=http://localhost:9000

# 1. Register and log in
curl -s -X POST $BASE/register \
  -H "Content-Type: application/json" \
  -d '{"name":"Alice","username":"alice","email":"alice@example.com","password":"secret123"}' | jq

TOKEN=$(curl -s -X POST $BASE/login \
  -H "Content-Type: application/json" \
  -d '{"username":"alice","password":"secret123"}' | jq -r '.data.token')

AUTH="-H \"Authorization: Bearer $TOKEN\""

# 2. Create a parent todo
PARENT=$(curl -s -X POST $BASE/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Launch product","dueDate":"2025-12-01T09:00:00Z"}' | jq -r '.data.id')

# 3. Add subtasks
SUBTASK=$(curl -s -X POST $BASE/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"title\":\"Write release notes\",\"parentId\":\"$PARENT\"}" | jq -r '.data.id')

# 4. Add a recurring standup
STANDUP=$(curl -s -X POST $BASE/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Daily standup","recurrenceRule":"daily","dueDate":"2025-06-01T09:00:00Z"}' \
  | jq -r '.data.id')

# 5. Add a dependency: release notes must be done before launch
TASK=$(curl -s -X POST $BASE/todos \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Final QA","dependsOnIds":["'"$SUBTASK"'"]}' | jq -r '.data.id')

# 6. Full-text search
curl -s "$BASE/todos/fts?q=release" \
  -H "Authorization: Bearer $TOKEN" | jq '.data.items[].todo.title'

# 7. Mark standup complete (triggers RecurringTodoJob)
curl -s -X PATCH $BASE/todos/$STANDUP \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"isCompleted":true}' | jq '.data.title'

# 8. Check audit trail
curl -s $BASE/todos/$STANDUP/audit \
  -H "Authorization: Bearer $TOKEN" | jq '.data[]|{fieldName,oldValue,newValue}'

# 9. List subtasks of the parent
curl -s $BASE/todos/$PARENT/subtasks \
  -H "Authorization: Bearer $TOKEN" | jq '.data[].title'

# 10. Export all todos async
curl -s -X POST $BASE/todos/export \
  -H "Authorization: Bearer $TOKEN" | jq '.data'
```
