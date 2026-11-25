# NKey + JWT

## Entities

1. Operator
2. Account
3. User

## Principle
- Operator is trusted by the server
- Account is signed by operator
- User is signed by account

## Flow

Process:
    1. Server sends random nonce (in INFO)
    2. Client presents User JWT + signed nonce (using SU private seed from .creds)
    3. Server verifies:
       - Nonce signature matches User JWT public key (AuthN: proves seed ownership)
       - User JWT signature matches Account / Signing Key in Resolver (not revoked)
       - Account JWT in Resolver matches Operator trusted by Server
    4. Access Granted (socket gets Account limits + Scoped Signing Key ACLs)

## NKey Pair

- Ed25519 cryptography
- Every entity gets NKey Pair
- Contains:
    - Public Key - Public ID + Signature Verifier
    - Private Seed - Proves Identity + Signs
    - JWT - Signed JSON chain/permission slip
    - .creds - File holding JWT + Private Seed
