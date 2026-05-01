# VaporTodo

A production-ready REST API for managing todos, built with [Vapor 4](https://vapor.codes), Fluent ORM, and PostgreSQL.

---

## Requirements

| Tool | Version |
|---|---|
| Swift | 6.0+ |
| Vapor | 4.115+ |
| PostgreSQL | 16+ |
| Docker + Docker Compose | any recent |

---

## Project Structure

```
Sources/VaporTodo/
├── configure.swift          # App bootstrap (DB, migrations, routes)
├── entrypoint.swift         # Main entry point
├── routes.swift             # Top-level route registration
├── Controllers/
│   └── TodoController.swift # Route handlers for all 5 operations
├── DTOs/
│   └── TodoDTO.swift        # Request/response structs + Todo extension
├── Migrations/
│   └── CreateTodo.swift     # Schema migration for the todos table
└── Models/
    └── Todo.swift           # Fluent model

Tests/VaporTodoTests/
└── VaporTodoTests.swift     # 17 integration tests (all green)
```

---

## Running Locally

### 1. Start the database

```bash
docker compose up -d db
```

This starts a PostgreSQL 16 container with:
- **Host:** `localhost:5432`
- **User:** `todo`
- **Password:** `todo`
- **Database:** `todo`

### 2. Run the server

Migrations run automatically on startup via `autoMigrate()`.

```bash
DATABASE_HOST=localhost \
DATABASE_PORT=5432 \
DATABASE_USERNAME=todo \
DATABASE_PASSWORD=todo \
DATABASE_NAME=todo \
swift run VaporTodo serve --hostname 0.0.0.0 --port 9000
```

The API is now available at `http://localhost:9000`.

### 3. Run with Docker Compose (full stack)

```bash
docker compose build
docker compose up app
```

The app listens on port **9000** when running via Docker Compose.

---

## Running Tests

Tests are full integration tests against a live PostgreSQL instance. Each test migrates up, runs, then reverts — leaving no state between tests.

```bash
# Make sure the db container is running first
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
Test run with 17 tests passed after 0.630 seconds.
```

---

## API Reference

### Base URL

```
http://localhost:9000
```

### Data Model

```jsonc
{
  "id": "uuid",
  "title": "string",
  "isCompleted": false,
  "createdAt": "2024-01-01T00:00:00Z",  // ISO 8601, set on create
  "updatedAt": "2024-01-01T00:00:00Z"   // ISO 8601, updated on save
}
```

### Pagination Envelope

All list endpoints return a paginated envelope:

```jsonc
{
  "items": [ /* array of todo objects */ ],
  "metadata": {
    "page": 1,
    "per": 10,
    "total": 42
  }
}
```

Default page size is **10**. Pass `?page=N&per=N` to override.

---

## Endpoints

### GET /todos — List all todos (paginated)

**Query params**

| Param | Type | Default | Description |
|---|---|---|---|
| `page` | Int | 1 | Page number (1-indexed) |
| `per` | Int | 10 | Items per page |

**Response** `200 OK`

```bash
# First page, default 10 items
curl -s http://localhost:9000/todos | jq

# Page 2 with 5 items per page
curl -s "http://localhost:9000/todos?page=2&per=5" | jq
```

<details>
<summary>Sample response</summary>

```json
{
  "items": [
    {
      "id": "2F3A1B4C-0000-0000-0000-000000000001",
      "title": "Buy groceries",
      "isCompleted": false,
      "createdAt": "2024-06-01T10:00:00Z",
      "updatedAt": "2024-06-01T10:00:00Z"
    }
  ],
  "metadata": {
    "page": 1,
    "per": 10,
    "total": 1
  }
}
```

</details>

---

### GET /todos/search — Search todos by title (case-insensitive)

**Query params**

| Param | Type | Required | Description |
|---|---|---|---|
| `title` | String | Yes | Substring to match (PostgreSQL `ILIKE`) |
| `page` | Int | No | Page number, default 1 |
| `per` | Int | No | Items per page, default 10 |

**Response** `200 OK` — same paginated envelope as `/todos`

**Error** `400 Bad Request` — if `title` is missing or blank

```bash
# Find all todos containing "grocery" (case-insensitive)
curl -s "http://localhost:9000/todos/search?title=grocery" | jq

# Paginated search
curl -s "http://localhost:9000/todos/search?title=buy&page=1&per=5" | jq

# Missing title → 400
curl -s -o /dev/null -w "%{http_code}" \
  "http://localhost:9000/todos/search"
```

<details>
<summary>Sample response</summary>

```json
{
  "items": [
    {
      "id": "2F3A1B4C-0000-0000-0000-000000000001",
      "title": "Buy groceries",
      "isCompleted": false,
      "createdAt": "2024-06-01T10:00:00Z",
      "updatedAt": "2024-06-01T10:00:00Z"
    }
  ],
  "metadata": {
    "page": 1,
    "per": 10,
    "total": 1
  }
}
```

</details>

---

### POST /todos — Create a todo

**Request body** `Content-Type: application/json`

| Field | Type | Required | Default |
|---|---|---|---|
| `title` | String | Yes | — |
| `isCompleted` | Bool | No | `false` |

**Validation:** `title` must be 1–500 characters. Empty title → `400 Bad Request`.

**Response** `201 Created`

```bash
# Minimal — title only
curl -s -X POST http://localhost:9000/todos \
  -H "Content-Type: application/json" \
  -d '{"title": "Buy groceries"}' | jq

# With isCompleted
curl -s -X POST http://localhost:9000/todos \
  -H "Content-Type: application/json" \
  -d '{"title": "Read the docs", "isCompleted": true}' | jq

# Empty title → 400
curl -s -X POST http://localhost:9000/todos \
  -H "Content-Type: application/json" \
  -d '{"title": ""}' | jq
```

<details>
<summary>Sample response</summary>

```json
{
  "id": "2F3A1B4C-0000-0000-0000-000000000001",
  "title": "Buy groceries",
  "isCompleted": false,
  "createdAt": "2024-06-01T10:00:00Z",
  "updatedAt": "2024-06-01T10:00:00Z"
}
```

</details>

---

### PATCH /todos/:id — Update a todo (partial)

All fields are optional. Only provided fields are changed; omitted fields are untouched.

**URL param:** `:id` — UUID of the todo

**Request body** `Content-Type: application/json`

| Field | Type | Required |
|---|---|---|
| `title` | String | No |
| `isCompleted` | Bool | No |

**Validation:** If `title` is provided it must not be empty → `400 Bad Request`.

**Response** `200 OK`

**Error** `404 Not Found` — if the ID does not exist

```bash
# Mark a todo complete (replace the UUID with a real one)
curl -s -X PATCH http://localhost:9000/todos/2F3A1B4C-0000-0000-0000-000000000001 \
  -H "Content-Type: application/json" \
  -d '{"isCompleted": true}' | jq

# Rename a todo
curl -s -X PATCH http://localhost:9000/todos/2F3A1B4C-0000-0000-0000-000000000001 \
  -H "Content-Type: application/json" \
  -d '{"title": "Buy organic groceries"}' | jq

# Rename and mark complete in one call
curl -s -X PATCH http://localhost:9000/todos/2F3A1B4C-0000-0000-0000-000000000001 \
  -H "Content-Type: application/json" \
  -d '{"title": "Done", "isCompleted": true}' | jq

# Nonexistent ID → 404
curl -s -o /dev/null -w "%{http_code}" \
  -X PATCH http://localhost:9000/todos/00000000-0000-0000-0000-000000000000 \
  -H "Content-Type: application/json" \
  -d '{"title": "ghost"}'
```

<details>
<summary>Sample response</summary>

```json
{
  "id": "2F3A1B4C-0000-0000-0000-000000000001",
  "title": "Buy organic groceries",
  "isCompleted": false,
  "createdAt": "2024-06-01T10:00:00Z",
  "updatedAt": "2024-06-01T11:30:00Z"
}
```

</details>

---

### DELETE /todos/:id — Delete a todo

**URL param:** `:id` — UUID of the todo

**Response** `204 No Content` — empty body

**Error** `404 Not Found` — if the ID does not exist

```bash
# Delete a todo
curl -s -o /dev/null -w "%{http_code}" \
  -X DELETE http://localhost:9000/todos/2F3A1B4C-0000-0000-0000-000000000001

# Nonexistent ID → 404
curl -s -o /dev/null -w "%{http_code}" \
  -X DELETE http://localhost:9000/todos/00000000-0000-0000-0000-000000000000
```

---

## Quick End-to-End Walkthrough

Copy-paste this sequence to exercise every endpoint in order:

```bash
BASE=http://localhost:9000

# 1. Create two todos
ID1=$(curl -s -X POST $BASE/todos \
  -H "Content-Type: application/json" \
  -d '{"title": "Write unit tests"}' | jq -r '.id')

ID2=$(curl -s -X POST $BASE/todos \
  -H "Content-Type: application/json" \
  -d '{"title": "Deploy to production", "isCompleted": false}' | jq -r '.id')

echo "Created: $ID1 and $ID2"

# 2. List all todos (paginated)
curl -s $BASE/todos | jq '.items[] | {id, title, isCompleted}'

# 3. Search by title (case-insensitive)
curl -s "$BASE/todos/search?title=test" | jq '.items[] | .title'

# 4. Mark the first todo complete
curl -s -X PATCH $BASE/todos/$ID1 \
  -H "Content-Type: application/json" \
  -d '{"isCompleted": true}' | jq '{title, isCompleted}'

# 5. Delete the second todo
curl -s -o /dev/null -w "Delete status: %{http_code}\n" \
  -X DELETE $BASE/todos/$ID2

# 6. Confirm only one todo remains
curl -s $BASE/todos | jq '.metadata.total'
```

---

## Error Responses

All errors follow Vapor's standard JSON error envelope:

```json
{
  "error": true,
  "reason": "Human-readable message"
}
```

| Status | When |
|---|---|
| `400 Bad Request` | Validation failed (empty title, blank search query) |
| `404 Not Found` | Todo with the given ID does not exist |
| `500 Internal Server Error` | Unexpected server-side failure |

---

## Database Migrations

Migrations run automatically on startup. To run or revert them manually:

```bash
# Apply pending migrations
swift run VaporTodo migrate

# Revert all migrations
swift run VaporTodo migrate --revert
```

Via Docker Compose:

```bash
docker compose run migrate     # apply
docker compose run revert      # revert
```

---

## Environment Variables

| Variable | Default | Description |
|---|---|---|
| `DATABASE_HOST` | `localhost` | PostgreSQL host |
| `DATABASE_PORT` | `5432` | PostgreSQL port |
| `DATABASE_USERNAME` | `vapor_username` | PostgreSQL user |
| `DATABASE_PASSWORD` | `vapor_password` | PostgreSQL password |
| `DATABASE_NAME` | `vapor_database` | PostgreSQL database name |
| `LOG_LEVEL` | `debug` | Vapor log level (`debug`, `info`, `warning`, `error`) |
