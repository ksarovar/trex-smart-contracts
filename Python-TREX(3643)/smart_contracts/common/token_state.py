"""Read a T-REX Token's state without calling it.

Algorand forbids re-entering an application that is already on the call stack, and modules / compliance contracts
run *inside* a token transfer (Token -> compliance -> module). So they read the token's global state
(`app_global_get_ex`) and ASA holdings directly instead of calling the token."""
from algopy import Account, Application, Bytes, UInt64, op, subroutine

MAX_SUPPLY = 18_446_744_073_709_551_615


@subroutine
def token_u64(token: UInt64, key: Bytes) -> UInt64:
    value, exists = op.AppGlobal.get_ex_uint64(Application(token), key)
    return value if exists else UInt64(0)


@subroutine
def token_balance(token: UInt64, account: Account) -> UInt64:
    asset = token_u64(token, Bytes(b"asset"))
    if asset == 0:
        return UInt64(0)
    bal, opted = op.AssetHoldingGet.asset_balance(account, asset)
    return bal if opted else UInt64(0)


@subroutine
def token_supply(token: UInt64) -> UInt64:
    """Circulating supply = ASA total - balance of the reserve (the token app account)."""
    asset = token_u64(token, Bytes(b"asset"))
    if asset == 0:
        return UInt64(0)
    reserve, _opted = op.AssetHoldingGet.asset_balance(Application(token).address, asset)
    return MAX_SUPPLY - reserve
