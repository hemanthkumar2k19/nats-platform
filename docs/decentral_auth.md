# NKey + JWT

## Entities

1. Operator
2. Account
3. User

## Principle

- Operator is trusted by the server
- Account is signed by operator
- User is signed by account

## NKey Pair

- Ed25519 cryptography
- Contains:
    - Public Key - Public ID + Signature Verifier
    - Private Seed - Proves Identity + Signs
    - JWT - Signed JSON chain/permission slip
    - .creds - File holding JWT + Private Seed per User

## Operation Flow

```text
client -> server: Connect
server -> client: nonce
client -> server: User JWT + Sign(nonce) using User Seed
server -> server: Fetch Account JWT & validate JWT chain (Operator -> Account -> User) + revocations
server -> server: Verify signed nonce using User Public Key (from User JWT)
```

## Coorindation Flow

### 1. Boot Strap
1. Create Operator and preload sys account
    - Configure NATS URL
2. Create Platform Admin User in SYS Account and Export platform-admin.creds
3. Generate nats-jwt-values from OP_JWT, SYS_ID and SYS_JWT
4. Deploy Cluster via Helm

### 2. Runtime - Tentant Onboarding
1. Create ECOMMERCE Account
    - Configure - Limits{conns, subs, payload, strs, cons, disk, memory}
2. Generate a Secondary SK and save in env
3. Promote Secondary SK to Scoped Signing Key - Inheriting Permissions
4. Push ECOMERCE Account JWT to Live Resolver

### Runtime - Workload Onboarding
1. Create Order-Client user inside ECOMMERCE Account signed using Secondary SK
    - Configure Expiry
2. Generate  order-client.creds and save in k8s secrets







