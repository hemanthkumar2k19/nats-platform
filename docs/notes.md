# NOTES

## AuthN / AuthZ Architecture Comparison

| Signal / Dimension | mTLS (`verify_and_map`) | Auth Callout (`auth_callout`) | Decentralized (`JWT + NKey`) |
|---|---|---|---|
| Identity Proof (AuthN) | X.509 client cert (Email/DNS/URI SAN or Subject DN) | External token/OIDC/mTLS/LDAP verified by Callout service | Signed User JWT + Ed25519 nonce signature (`SU` seed) |
| Where AuthZ (ACLs) Live | Static `nats.conf` (`accounts`/`users`) | External IdP / policy engine -> minted into User JWT on connect | Signed User JWT (minted offline/CI via Account Signing Key `SA`) |
| NATS Config Model | Centralized (`nats.conf` via Helm) | Hybrid (Accounts in `nats.conf` or JWT; Users external) | Decentralized (Server only trusts Operator `O` + Resolver) |
| New User / ACL Change | Edit `nats-values.yaml` + `SIGHUP` hot reload | Zero `nats.conf` edit (handled in IdP/Callout service) | Zero `nats.conf` edit (mint `.creds` via `nsc` + `SA` key) |
| Live Socket ACL Update | Applies in-memory to open sockets on `SIGHUP` | Applies on reconnect only (or kick socket via `$SYS`) | Applies on reconnect/new `.creds`; Account limits push live |
| Account & Quota Updates | Edit `nats-values.yaml` + `SIGHUP` hot reload | Edit `nats-values.yaml` (or JWT resolver if combined) | Push Account JWT live via `$SYS.REQ.CLAIMS.UPDATE` (no Helm) |
| Credential Revocation | PKI CRL/OCSP/short TTL + remove from `nats.conf` | Revoke in IdP + disconnect active socket if immediate | `nsc revocations add-user --at` + push Account JWT live |
| Runtime Auth SPOF | None on connect (local CA verification only) | Yes - Callout service must be HA on `$SYS.REQ.USER.AUTH` | None on connect (pure local Ed25519 signature verification) |
| Team Self-Service | Low (Platform owns `nats.conf` user/ACL PRs) | High (delegated to org IAM / IdP / policy engine) | High (App teams mint `.creds` with delegated `SA` key) |
| Initial Setup / Toggle | `verify_and_map` / listener TLS toggles need care/restart | Enabling/modifying `auth_callout` requires rolling restart | Switching to `operator` + `resolver` requires initial restart |
| NACK Integration | K8s Secret with client cert/key matching `nats.conf` user | K8s Secret with credential accepted by Callout (`$JS.API.>`) | K8s Secret with scoped `.creds` signed by Account (`$JS.API.>`) |
| Operational Overhead & Fit | Low-Med; best with org PKI/SPIFFE and stable user list | High (run HA Callout app); best for OIDC/Vault/LDAP/OPA | Med-High (`nsc` CI + NKey custody); best for native NATS multi-tenancy & edge |


## Lame Duck Mode

- This is for graceful shutdown mechanism
- Avoids
    - In-flight messages and ACKs
    - Client Reconnect Strom
    - Raft Leadership
    - Routing new clients

```text
t=0s                t=10s                           t=40s                 t=60s
|--- Grace Period ---|---- Eviction (Duration) ------|--- 20s Buffer ------|
|     (10s)          |           (30s)               |                     |
LDM triggered        No forced drops yet;            Spread-out kicks      K8s SIGKILL
INFO {ldm:true}      clients migrate voluntarily     of remaining clients  deadline
Raft leaders moved
```