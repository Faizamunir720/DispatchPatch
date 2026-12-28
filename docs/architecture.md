# Recovery boundaries

```mermaid
flowchart LR
  UI[Flutter role views] --> Session[Riverpod session]
  Session --> HTTP[Dio]
  HTTP --> API[FastAPI]
  API --> Commands[Human command service]
  Commands --> Rules[Policy and ownership]
  Commands --> DB[(SQLite)]
  DB --> Worker[Persistent case worker]
  Worker --> Qwen[Ollama structured selection]
  Qwen --> Worker
  Worker --> Gateway[Typed tool gateway]
  Gateway --> Rules
  Gateway --> Router[OR-Tools]
  Router --> Validator[Independent route checks]
  Gateway --> DB
  DB --> API
```

## Key invariants

An event is durable when its command and replay receipt commit together. An OPEN case is the queue item. Cases without outstanding requests are eligible for work on restart. A model response never holds a database lock or supplies actor identity. The worker snapshots the case, waits for a decision, reacquires the lock and checks the case and branch. A concurrent state change discards the obsolete decision. Supervisor approval attaches to the exact case and proposal version. A denied or rejected receiver is excluded on later attempts. A fresh proposal requires fresh approval.

The solver computes service-start ETAs including waiting, travel, and five minutes of service. The validator checks group coverage, custody, capacity, availability and all windows. Acceptance reserves incoming units. Confirming the same ordered parcel list as both riders creates a transfer receipt. Assignment and holder change together only on authorized commit. Verification rechecks receipt, manifest versions, approval at commit, rider consent and proof for every parcel. Returns require an approved return plan and a distinct hub receipt.
