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

## Design challenges

### Relaying through untrusted phones

A relay needs the packet ID and hop limit to forward a request. The amount, account IDs, test PIN hash, nonce, and timestamp travel inside an AES-256-GCM envelope. RSA-OAEP wraps the one-time AES key for the server. When an intermediary changes the encrypted payload, the server rejects the packet after the authentication check fails.

### Handling duplicate deliveries

Several bridge phones can receive and upload copies of the same packet. The first request to atomically claim the ciphertext hash proceeds to decryption and settlement. Later copies receive `DUPLICATE_DROPPED`. A unique ledger constraint provides a second check, and the concurrency test verifies one debit when three threads submit the same packet.

### Rejecting stale replays

A party that saves an old packet can try to submit it again. The timestamp inside the encrypted payload lets the server reject packets past the configured freshness window, which defaults to 24 hours. The cache suppresses identical copies within its retention window, and the ledger guards against a second write for the same hash. A fresh instruction has its own nonce and encryption key, so two separately created payments are processed independently.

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

## Remaining challenges

- **Available funds and double-spending.** A queued payment reserves no funds. Two distinct offline instructions can compete for the same balance, and the ledger checks available funds when each reaches the server. Receivers have no settlement confirmation while the packet is in transit.
- **Real Bluetooth transport.** The simulator treats every virtual phone as nearby. A device implementation would need to handle peer discovery, permissions, short or interrupted connections, and background operation.
- **Privacy and accountability.** Encryption protects the payload, while packet IDs, hop limits, and relay activity remain observable. A live system would need a policy for what relay metadata is retained and who can access it.
- **Bank authorization and keys.** The demo hashes the test PIN without bank verification and generates a new server RSA key pair on startup. Real settlement would require an authorized payment provider and managed keys.
