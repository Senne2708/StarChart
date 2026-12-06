# Star Chart API

The server exposes two public HTTP endpoints for authentication and one authenticated WebSocket endpoint for everything else.

Base URL (development): `http://127.0.0.1:3000`

| Method | Path | Auth | Description |
| --- | --- | --- | --- |
| `POST` | `/login` | None | Exchange a teacher's username and password for a JWT (valid for 1 hour) |
| `POST` | `/create_login` | Admin code (in body) | Create a new teacher account |
| `GET` | `/ws` | JWT in `Authorization` header | Upgrade to a WebSocket for real-time data and updates |

---

## Authentication

Both endpoints take a JSON body with `Content-Type: application/json`. The body can be at most 4 KiB.

Both also return these errors for a bad request:

| Status | Meaning |
| --- | --- |
| `400` | The body is not valid JSON |
| `413` | The body is larger than 4 KiB |
| `415` | `Content-Type` is missing or not `application/json` |
| `422` | The JSON is missing a field or has a field of the wrong type |
| `429` | Too many attempts, see below. The `Retry-After` header says how many seconds to wait. |

**Rate limits** (defaults, set in `star_chart_server/src/main.rs`):

- **Per client address:** 30 requests a minute, shared by both endpoints. It is checked before the body is read, so refused requests cost almost nothing. Behind a reverse proxy, the address comes from `X-Forwarded-For` (see [deployment.md](deployment.md)), or from `Fly-Client-IP` on Fly.io (see [deployment-fly.md](deployment-fly.md)).
- **Wrong passwords, per username:** 5, then one more every 3 minutes. A correct login doesn't count. Once the limit is reached, `/login` returns `429` for that username even with the right password. Unknown usernames are limited the same way, so a `429` doesn't show whether a username exists.
- **Wrong admin codes, for the whole server:** 5, then one more every 3 minutes. Once reached, `/create_login` returns `429` even with the right code.

### `POST /login`

Request body:

```json
{ "username": "teacher1", "password": "..." }
```

Response `200 OK`:

```json
{ "token": "<jwt>" }
```

| Status | Meaning |
| --- | --- |
| `200` | Success, token returned |
| `401` | Unknown username or wrong password. The two cases can't be told apart, by design: an unknown username still runs a full password check, so response times are similar. |
| `500` | Internal error |

**Token details**

- Algorithm: HS256, signed with `JWT_SECRET`.
- Lifetime: 1 hour from issue. There is no refresh endpoint, so log in again when it expires.

### `POST /create_login`

Creates a teacher account. The `admin_code` must match the server's `ADMIN_PASSWORD`.

Request body:

```json
{ "username": "teacher1", "password": "...", "admin_code": "..." }
```

The success response has an empty body. It does not return a token, so call `/login` afterwards.

| Status | Meaning |
| --- | --- |
| `201` | Account created |
| `401` | Wrong admin code |
| `409` | A teacher with that username already exists |
| `422` | The username or password breaks the rules below (also returned for a missing field) |
| `500` | Internal error (e.g. hashing or database failure) |

- `username` is trimmed, and must not be empty or longer than 50 characters. `/login` trims the username too.
- `password` must be 8 to 128 characters. It is not trimmed.
- These are checked before the admin code.

---

## WebSocket

### Connecting

`GET /ws` with a valid token:

```
Authorization: Bearer <jwt>
```

A missing, malformed or expired token is rejected with `401` before the upgrade happens, and so is a valid token for a teacher who no longer exists. The teacher named in the token is remembered for the whole connection, and every change made on it is recorded under that teacher. The token is only checked then: a connection that is already open stays open after its token expires.

> **Browser note:** the browser `WebSocket` constructor cannot set custom headers, so a browser client cannot authenticate against `/ws`. The desktop app connects from its Rust code (`src-tauri`), which can set the header, and passes the data on to the React UI.

**Limits:** a single WebSocket message or frame can be at most 16 KiB. Only text frames are handled. Binary frames are ignored, and get no reply.

**Keep-alive:** the server sends a WebSocket ping every 30 seconds, so proxies don't close a connection that's quiet for a whole lesson. Clients must answer with a pong; most WebSocket libraries, including tungstenite, do this automatically.

### Message envelope

Both directions use the same shape. A numeric `id` sits next to a `msg` object, which holds the message `type` and its `data`.

**Client → server**

```json
{ "id": 1, "msg": { "type": "<message_type>", "data": { } } }
```

- `id` is chosen by the client and must be a non-negative integer.
- `data` is omitted for messages that take no parameters.

**Server → client**

```json
{ "id": 1, "msg": { "type": "<message_type>", "data": { } } }
```

- For a reply, `id` echoes the `id` of the client message it answers.
- For a broadcast, or a reply to a message that couldn't be parsed, `id` is `null`.
- `data` is omitted when the message has no payload (`ack`, `resync`).

### Request/reply and broadcast

- **Every client message gets exactly one reply.** The reply is the requested data, an `ack`, or an `error`.
- **Messages that change data reply with `ack`, then broadcast the change** to every connected client, including the sender, with `"id": null`. The sender gets the `ack` first, and the new data arrives in the broadcast.
- If a message can't be parsed, the reply has `"id": null` and error code `bad_format`.
- The broadcast buffer holds 64 messages. A client that falls further behind skips the missed broadcasts and gets a `resync` message instead. On `resync`, and after reconnecting, clients should re-fetch state (`get_students`, `get_activities`).
- When the server shuts down, it closes every open WebSocket with a close frame.

### Client messages

| `type` | `data` | Reply | Broadcast |
| --- | --- | --- | --- |
| `get_students` | none | `students` | no |
| `get_teachers` | none | `teachers` | no |
| `get_activities` | none | `activities` | no |
| `add_student` | `{ "student_name": string, "key_stage": "ks3" \| "ks4" }` | `ack` | `student_added` |
| `add_activity` | `{ "student_id": int, "reward_description": string, "star_diff": int, "kind": "reward" \| "take_away" \| "cash_in", "subject": Subject }` | `ack` | `activity_added` |
| `remove_activity` | `{ "activity_id": string }` | `ack` | `activity_removed` |
| `remove_student` | `{ "student_id": int }` | `ack` | `student_removed` |

**Validation**

- `student_name` is trimmed, and must not be empty or longer than 100 characters.
- `reward_description` is trimmed, and must not be empty or longer than 200 characters.
- `key_stage` must be exactly `"ks3"` or `"ks4"`, in lowercase. Anything else, including `"KS3"`, fails with `bad_format`.
- `kind` says what the change is for, and must match the sign of `star_diff`:
  - `reward`: `star_diff` from 1 to 100.
  - `take_away` (e.g. for behaviour) or `cash_in` (spent on a reward): `star_diff` from −1 to −100.
  - Anything else fails with `invalid_input`. An unknown `kind` string fails with `bad_format`.
- `star_diff` must fit in a signed 16-bit integer (−32768 to 32767). A value outside that range fails with `bad_format`, not `invalid_input`.
- `subject` is the class the stars belong to (see **Subject** below). An unknown or missing `subject` fails with `bad_format`.
- Balances are kept per class. A change that would take the student's balance in that class below zero fails with `invalid_input` (e.g. `"student 3 doesn't have enough Art stars"`), and nothing is written. Stars in one class can't be spent in another.
- `add_activity` is always recorded under the logged-in teacher, taken from the login token when the WebSocket opened. Clients can't choose the teacher; a `teacher_id` field in the message is ignored.
- `add_activity` fails with `not_found` if the student does not exist.
- `remove_activity` deletes the activity, which undoes its `star_diff`. It fails with `invalid_input` if that would take the student's balance in that class below zero (e.g. removing a Maths reward whose stars were cashed in afterwards), and with `not_found` for an unknown id.
- `remove_student` permanently deletes the student and all of their activities. It fails with `not_found` for an unknown id.
- Any logged-in teacher can remove any activity or student.

**Examples**

```json
{ "id": 1, "msg": { "type": "get_students" } }

{ "id": 2, "msg": { "type": "add_student",
  "data": { "student_name": "Alex Smith", "key_stage": "ks3" } } }

{ "id": 3, "msg": { "type": "add_activity",
  "data": { "student_id": 1,
            "reward_description": "Great homework", "star_diff": 2,
            "kind": "reward", "subject": "maths" } } }
```

### Server messages

| `type` | `data` | Sent as |
| --- | --- | --- |
| `students` | `Student[]` (ordered by `id`) | reply to `get_students` |
| `teachers` | `Teacher[]` (ordered by `id`) | reply to `get_teachers` |
| `activities` | `Activity[]` (newest first) | reply to `get_activities` |
| `ack` | none | reply to any message that changes data |
| `resync` | none | sent with `"id": null` when the client missed broadcasts. Re-fetch state. |
| `student_added` | `Student` | broadcast after `add_student` |
| `activity_added` | `{ "activity": Activity, "student": Student }` | broadcast after `add_activity`. `student` carries the updated `balances` and `earned_stars`. |
| `activity_removed` | `{ "activity_id": string, "student": Student }` | broadcast after `remove_activity`. `student` carries the updated `balances` and `earned_stars`. |
| `student_removed` | `{ "student_id": int }` | broadcast after `remove_student`. Clients should also drop that student's activities. |
| `error` | `{ "code": string, "message": string }` | reply to any failed message |

**Examples**

```json
// Reply to get_students
{ "id": 1, "msg": { "type": "students", "data": [
  { "id": 1, "name": "Alex Smith", "ks": "ks3",
    "balances": { "art": 2, "ilp": 0, "maths": 5, "english": 1, "science": 0,
                  "humanities": 0, "citizenship": 3, "vocational": 0, "options": 1 },
    "earned_stars": 15 }
] } }

// Reply to add_activity
{ "id": 3, "msg": { "type": "ack" } }

// Broadcast after add_activity
{ "id": null, "msg": { "type": "activity_added", "data": {
  "activity": {
    "id": "019012ab-3c4d-7e5f-8a9b-0c1d2e3f4a5b",
    "student_id": 1,
    "teacher_id": 1,
    "reward_description": "Great homework",
    "star_diff": 2,
    "timestamp": "2026-11-05T21:07:00.123456Z",
    "kind": "reward",
    "subject": "maths"
  },
  "student": { "id": 1, "name": "Alex Smith", "ks": "ks3",
    "balances": { "art": 2, "ilp": 0, "maths": 7, "english": 1, "science": 0,
                  "humanities": 0, "citizenship": 3, "vocational": 0, "options": 1 },
    "earned_stars": 17 }
} } }

// Error reply
{ "id": 4, "msg": { "type": "error",
  "data": { "code": "not_found", "message": "student 99 not found" } } }
```

### Data types

**Student**

| Field | Type | Notes |
| --- | --- | --- |
| `id` | integer | Auto-incremented |
| `name` | string | Not unique |
| `ks` | `"ks3"` \| `"ks4"` | Key stage |
| `balances` | object, `Subject` → integer | Stars left to spend in each class: awarded − taken away − cashed in. Always has every class, 0 if none. Never negative. |
| `earned_stars` | integer | Awarded − taken away, across all classes. Cash-ins don't lower it. The leaderboard ranks by this. |

Both are worked out from the student's activities, not stored separately, so removing an activity updates them too.

**Subject**

The classes every student takes, the same for KS3 and KS4: `"art"`, `"ilp"`, `"maths"`, `"english"`, `"science"`, `"humanities"`, `"citizenship"`, `"vocational"`, `"options"`.

**Teacher**

| Field | Type | Notes |
| --- | --- | --- |
| `id` | integer | Auto-incremented |
| `name` | string | The login username (unique). The password hash is never sent. |

**Activity**

| Field | Type | Notes |
| --- | --- | --- |
| `id` | string | UUID v7 |
| `student_id` | integer | |
| `teacher_id` | integer | |
| `reward_description` | string | |
| `star_diff` | integer | 16-bit signed. Positive = awarded, negative = taken away or cashed in |
| `timestamp` | string | RFC 3339, UTC |
| `kind` | `"reward"` \| `"take_away"` \| `"cash_in"` | |
| `subject` | `Subject` | The class the stars belong to |

### Error codes

| `code` | Meaning |
| --- | --- |
| `bad_format` | The message was not valid JSON for the protocol: an unknown `type`, a missing field, a wrong type or a number out of range. `id` is `null`, and `message` holds the parser's error text. |
| `invalid_input` | Validation failed. `message` explains why. |
| `not_found` | A referenced student or teacher does not exist |
| `conflict` | A unique constraint was violated. No current WebSocket message can trigger it. |
| `internal_error` | Something went wrong on the server. `message` is always `"internal error"`, and the details are in the server log. |
