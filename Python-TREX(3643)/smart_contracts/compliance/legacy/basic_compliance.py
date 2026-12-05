"""Port of `compliance/legacy/BasicCompliance.sol` (T-REX v3-style compliance bound directly to a token)."""
import abc

from algopy import Account, BoxMap, Bytes, Global, GlobalState, Txn, UInt64, arc4, subroutine

from smart_contracts.common import errors as err
from smart_contracts.common.interfaces import IIdentityRegistry, IToken
from smart_contracts.common.roles import Ownable
from smart_contracts.common.token_state import token_u64


class BasicCompliance(Ownable, abc.ABC):
    def __init__(self) -> None:
        super().__init__()
        self.token_bound_app = GlobalState(UInt64(0), key="token")
        self.token_agents = BoxMap(Account, bool, key_prefix=b"ta")

    @subroutine
    def _init_basic(self, owner: Account) -> None:
        self._init_owner(owner)

    # ------------------------------------------------------------------ guards / helpers

    @subroutine
    def only_token(self) -> None:
        assert self.token_bound_app.value != 0 and Global.caller_application_id == self.token_bound_app.value, err.NOT_BOUND_TOKEN

    @subroutine
    def _is_token_agent(self, account: Account) -> bool:
        """Registered token agent of this compliance, or (outside a token call) an agent of the bound token.

        During a transfer the token is on the call stack and Algorand forbids re-entering it, so only the agents
        registered here with `add_token_agent` count inside transfer hooks / checks."""
        if self.token_agents.get(account, default=False):
            return True
        token = self.token_bound_app.value
        if token == 0 or Global.caller_application_id == token:
            return False
        ok, _t = arc4.abi_call(IToken.is_agent, arc4.Address(account), app_id=token, fee=0)
        return ok.native

    @subroutine
    def only_admin(self) -> None:
        """`onlyAdmin`: owner or an agent of the bound token."""
        is_admin = Txn.sender == self.owner.value
        if not is_admin and self.token_bound_app.value != 0:
            ok, _t = arc4.abi_call(IToken.is_agent, arc4.Address(Txn.sender), app_id=self.token_bound_app.value, fee=0)
            is_admin = ok.native
        assert is_admin, err.NOT_ADMIN

    @subroutine
    def _registry(self) -> UInt64:
        return token_u64(self.token_bound_app.value, Bytes(b"ir"))

    @subroutine
    def identity_of(self, account: Account) -> UInt64:
        if account == Global.zero_address:
            return UInt64(0)
        registry = self._registry()
        res, _t = arc4.abi_call(IIdentityRegistry.identity, arc4.Address(account), app_id=registry, fee=0)
        return res.native

    @subroutine
    def country_of(self, account: Account) -> UInt64:
        registry = self._registry()
        res, _t = arc4.abi_call(IIdentityRegistry.investor_country, arc4.Address(account), app_id=registry, fee=0)
        return res.native

    # ------------------------------------------------------------------ token agents / binding

    @arc4.abimethod
    def add_token_agent(self, agent_address: arc4.Address) -> None:
        self.only_owner()
        assert not self.token_agents.get(agent_address.native, default=False), err.AGENT_REGISTERED
        self.token_agents[agent_address.native] = True
        arc4.emit("TokenAgentAdded(address)", agent_address)

    @arc4.abimethod
    def remove_token_agent(self, agent_address: arc4.Address) -> None:
        self.only_owner()
        assert self.token_agents.get(agent_address.native, default=False), err.AGENT_NOT_REGISTERED
        del self.token_agents[agent_address.native]
        arc4.emit("TokenAgentRemoved(address)", agent_address)

    @arc4.abimethod(readonly=True)
    def is_token_agent(self, agent_address: arc4.Address) -> bool:
        return self.token_agents.get(agent_address.native, default=False)

    @arc4.abimethod(readonly=True)
    def is_token_bound(self, token: arc4.UInt64) -> bool:
        return token.native != 0 and token.native == self.token_bound_app.value

    @arc4.abimethod(readonly=True)
    def token_bound(self) -> UInt64:
        return self.token_bound_app.value

    @arc4.abimethod
    def bind_token(self, token: arc4.UInt64) -> None:
        is_token = token.native != 0 and Global.caller_application_id == token.native
        assert Txn.sender == self.owner.value or (self.token_bound_app.value == 0 and is_token), err.ONLY_OWNER_OR_TOKEN
        assert token.native != 0, err.ZERO_ADDRESS
        self.token_bound_app.value = token.native
        arc4.emit("TokenBound(uint64)", token)

    @arc4.abimethod
    def unbind_token(self, token: arc4.UInt64) -> None:
        is_token = token.native != 0 and Global.caller_application_id == token.native
        assert Txn.sender == self.owner.value or is_token, err.ONLY_OWNER_OR_TOKEN
        assert token.native == self.token_bound_app.value, err.TOKEN_NOT_BOUND
        self.token_bound_app.value = UInt64(0)
        arc4.emit("TokenUnbound(uint64)", token)
