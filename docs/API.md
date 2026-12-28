# Local API

FastAPI publishes JSON Schema and an interactive client at /openapi.json and /docs. Use JSON and the Authorization header with Bearer followed by the opaque session token on every call except login.

|Method and path|Contract|
|---|---|
|POST /login|Send user and password. Receive actor (without U-) and token.|
|GET /state|Role projection of the branch. Includes actor, now (minutes since midnight PKT), revision, branch, orders, fleet, cases, inbox. Supervisor adds audit, agent and report. Use poll=true for background reads without extending idle timeout.|
|POST /command|Required key, action, target. Successful commands return key, target, case and revision. A replay adds replay=true. A key reused for different content conflicts.|
|POST /logout|Revokes current token.|

All commands are limited to the authenticated actor's scope. Invalid credentials or expiry return 401. Permission failures return 403, unknown resources 404, stale or invalid transitions 409 and schema errors 422. Read detail for the reason. Re-read state after a conflict. Do not reuse a key across users.

|action|target and additional fields|
|---|---|
|incident|Rider ID for RIDER_UNAVAILABLE or HANDOVER_REQUIRED. Otherwise shipment ID for CUSTOMER_UNAVAILABLE, FAILED_ATTEMPT, RESCHEDULE, INCORRECT_ADDRESS, COD_UNPAID or REFUSED. Send type in reason. key becomes the case ID.|
|approve, deny, resume|Case ID and version. Supervisor only. resume retries a blocked model.|
|reject, accept|Case ID and version. reject requires reason CAPACITY or DECLINED.|
|handover|Case ID, version, node HUB and parcels array exactly matching plan order. Each rider separately attests arrival and all parcels.|
|confirm, refuse|Case ID, version and integer start and end minutes for confirmation.|
|collect, deliver, return|Shipment ID. For delivery supply proof P-Sxxx and collected true if COD. Return requires RET-Sxxx at HUB.|
|arrive|Own rider ID to simulate arrival at HUB for collection or return.|
|create|Shipment ID, customer, node, rider, units, cod, start and end.|
|advance|B01 and minutes, supervisor only.|
|read|Own notification key.|

Example outage command

```json
{"key":"E201","action":"incident","target":"R02","reason":"RIDER_UNAVAILABLE"}
```

## Internal worker

The worker snapshots the case, releases the transaction for model selection and compares the revision, simulated clock and full case again before invoking any operation. The model returns an integer index constrained to the offered registry. The host binds trusted case and version fields. Tool input uses Call and output uses Result in backend/schemas.py. No public tool endpoint exists. The policy restricts available operations at each state. Qwen orders evidence gathering and chooses travel or early-finish optimization. Approval and execution gates cannot be skipped. The runtime executes mandatory validation, consent requests, transfer checks, commit and verification directly. Each tool outcome is retained in audit. Human responses resume eligible cases via the local worker.

SQLite stores one branch aggregate as JSON, including all orders, riders, cases, plans, reservations and inboxes. SQLAlchemy manages connections and explicit BEGIN IMMEDIATE transactions. Accounts, token digests, idempotency receipts and append-only events have separate tables. This trades fine-grained concurrent writes for simple atomicity on a single 15-order branch. Run one server worker.

Rider consent and handover requests include the approved plan kind and optional customer window. The deadline is capped by proposal expiry. Other riders' unrelated route stops are excluded.
