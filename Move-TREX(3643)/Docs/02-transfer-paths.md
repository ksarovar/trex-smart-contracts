# 2. Transfer paths

On EVM the only way to move an ERC-3643 token is the token's own `transfer`. On Aptos any wallet can call the
standard `0x1::primary_fungible_store::transfer`. The token registers **dispatchable fungible-asset hooks**, so both
paths run the same checks.

```mermaid
flowchart TD
    A["token::transfer(sender, token, to, amount)"] --> C1
    B["0x1::primary_fungible_store::transfer (any wallet)"] --> W["token::withdraw_hook<br/>records pending sender"] --> D["token::deposit_hook<br/>takes pending sender"] --> C1
    C1{"paused?"} -->|yes| X1["abort E_PAUSED"]
    C1 -->|no| C2{"sender or receiver frozen?"}
    C2 -->|yes| X2["abort E_WALLET_FROZEN"]
    C2 -->|no| C3{"amount > balance - frozen?"}
    C3 -->|yes| X3["abort E_INSUFFICIENT_BALANCE"]
    C3 -->|no| C4{"receiver verified AND compliance.can_transfer?"}
    C4 -->|no| X4["abort E_TRANSFER_NOT_POSSIBLE"]
    C4 -->|yes| OK["move tokens, compliance.transferred, Transfer event"]
```

## Wallet path in detail

```mermaid
sequenceDiagram
    participant W as wallet
    participant P as 0x1 primary_fungible_store
    participant F as 0x1 dispatchable_fungible_asset
    participant T as trex token hooks
    participant C as modular_compliance
    W->>P: transfer(token, to, amount)
    P->>F: withdraw(sender store)
    F->>T: withdraw_hook: not paused, free balance, record pending
    P->>F: deposit(receiver store)
    F->>T: deposit_hook: match pending, receiver verified
    T->>C: can_transfer(ctx) then transferred(ctx)
```

Rules enforced by the hooks:

* A deposit must complete the withdraw just made: same amount, one at a time. Otherwise it aborts with
  `E_DIRECT_DEPOSIT` / `E_TRANSFER_IN_PROGRESS`, so tokens can't be smuggled into a store.
* Frozen stores are rejected by the framework before the hook runs.
* Inside a hook, `primary_fungible_store` and `dispatchable_fungible_asset` are already on the call stack. The token
  therefore reads balances and frozen flags through `fungible_asset` directly (re-entering a module is forbidden).

## Agent operations bypass the hooks

`mint`, `burn`, `forced_transfer` and recovery use the FA `MintRef` / `BurnRef` / `TransferRef`, exactly as
T-REX agents bypass the investor transfer rules (the receiver of a forced transfer must still be verified).
