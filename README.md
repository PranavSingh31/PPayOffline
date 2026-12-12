# PPayOffline

PPayOffline is a Spring Boot demo of **deferred payment settlement over a simulated mesh**. A virtual phone creates an encrypted payment packet. Nearby virtual phones relay copies until an online bridge can deliver the packet to the server. The server checks the packet and updates a local ledger of fictional balances.

The browser dashboard runs the full simulation on one computer. It uses five seeded `@demo` accounts and a test PIN. Bluetooth traffic, UPI authorization, and bank settlement are represented by the simulation.

**Stack** · Java 17 · Spring Boot 3.3.5 · Thymeleaf · Spring Data JPA · H2 · Maven

## Run locally

You need JDK 17 or newer. The Maven Wrapper downloads Maven and the project dependencies on first use. H2 runs in memory, so there is no separate database to install.

**Windows (PowerShell)**

```powershell
.\mvnw.cmd spring-boot:run
```

**macOS or Linux**

```bash
./mvnw spring-boot:run
```

Open [the dashboard](http://localhost:8080/) after Spring Boot starts. Press **Ctrl+C** in the terminal to stop the server.

If port 8080 is busy, set the `SERVER_PORT` environment variable or change `server.port` in [application.properties](src/main/resources/application.properties).

## Walk through a payment

1. Select `pranav.singh@demo` as the sender and `krit.jain@demo` as the recipient. Enter ₹500 and the test PIN `1234`, then click **Inject into Mesh**. The sender phone now holds one encrypted packet. The dashboard disables the sender’s own ID in the recipient menu, and the backend rejects self-transfers.
2. Click **Run Gossip Round**. The other four simulated phones receive copies, including the online bridge. Each forwarded copy has one fewer hop remaining. Another round leaves that packet where it already is because each device skips packet IDs it holds.
3. Click **Bridges Upload to Backend**. The bridge hands its packets to the ingestion service. For the sample payment, Pranav’s balance drops from ₹5,000 to ₹4,500 and Krit’s rises from ₹1,000 to ₹1,500. The **Transaction Ledger** shows the result.
4. Click **Bridges Upload to Backend** again. The activity log reports `DUPLICATE_DROPPED` for the same ciphertext, and the balances stay the same.

**Reset Mesh + Cache** clears queued packets and the in-memory duplicate cache. Restart the server to restore all five starting balances and clear the ledger.

## How the packet moves

```mermaid
flowchart LR
    Sender["Virtual sender"] -->|"Encrypt payment instruction"| Packet["Mesh packet"]
    Packet -->|"Copy to nearby virtual phones"| Bridge["Online bridge"]
    Bridge --> Ingest["Bridge ingestion"]
    Ingest -->|"Hash, claim, decrypt and check freshness"| Ledger["H2 settlement ledger"]
```

| Stage | Implementation |
| --- | --- |
| **Encrypt** | AES-256-GCM encrypts the JSON instruction. RSA-2048 OAEP with SHA-256 wraps the AES key. Relays carry the Base64 envelope and can read outer routing metadata such as packet ID and hop limit. |
| **Deduplicate** | The server hashes the received Base64 ciphertext string with SHA-256. An atomic `ConcurrentHashMap.putIfAbsent` lets only one copy with that hash proceed within the cache window. A unique database constraint on the packet hash also protects the ledger. |
| **Check freshness** | The server checks the timestamp in the encrypted payload against the configured age window, which defaults to 24 hours. The field is named `signedAt` in the model and represents a timestamp. |
| **Settle** | A database transaction applies the debit and credit and writes the ledger entry. Account version fields provide optimistic locking for concurrent updates. |

The default mesh has one online bridge. The concurrency test covers three simultaneous deliveries of the same packet.

## API reference

| Method | Route | Purpose |
| --- | --- | --- |
| `GET` | `/` | Open the demo dashboard |
| `GET` | `/api/server-key` | Get the server’s Base64 RSA public key |
| `POST` | `/api/demo/send` | Encrypt a demo payment and queue the packet |
| `POST` | `/api/mesh/gossip` | Run one round of packet forwarding |
| `POST` | `/api/mesh/flush` | Process packets held by online bridges |
| `POST` | `/api/mesh/reset` | Clear queued packets and the duplicate cache |
| `GET` | `/api/mesh/state` | Inspect virtual phones and packet counts |
| `GET` | `/api/accounts` | List demo accounts and balances |
| `GET` | `/api/transactions` | List the 20 most recent ledger entries |
| `POST` | `/api/bridge/ingest` | Submit an encrypted packet directly |

The bridge endpoint takes `packetId`, `ttl`, `createdAt` (epoch milliseconds), and `ciphertext` (Base64). Optional headers `X-Bridge-Node-Id` and `X-Hop-Count` supply relay metadata. When checking a debit, use the ledger entry’s status. The current bridge response can say `SETTLED` when the ledger records `REJECTED` for insufficient funds.

## Tests

```powershell
.\mvnw.cmd test
```

On macOS or Linux, run `./mvnw test`. [IdempotencyConcurrencyTest](src/test/java/com/demo/upimesh/IdempotencyConcurrencyTest.java) covers the encryption round trip, rejection of modified ciphertext, and simultaneous delivery from three bridges with one balance update.

## Deploy on Render

Connect a repository containing this project to a Render Blueprint. The included [render.yaml](render.yaml) configures a free Docker web service, and the [Dockerfile](Dockerfile) builds and runs the Spring Boot JAR. Use the HTTPS URL shown in the Render dashboard once deployment succeeds.

The hosted configuration disables the H2 console. Visitors share the same demo balances, and server restarts or idle shutdowns reset them.

## Demo boundaries

- **Packet delivery and settlement happen at different times.** A queued instruction reserves no funds. The local ledger checks the sender’s balance when the bridge delivers the packet.
- **Duplicate tracking applies to the same ciphertext.** Separately created instructions receive fresh encryption keys and are processed independently.
- **The PIN is a test input.** The demo hashes it before encryption and performs no bank PIN verification. The server generates a new RSA key pair on startup.
