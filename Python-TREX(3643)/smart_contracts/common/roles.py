"""Ownable (OpenZeppelin `OwnableUpgradeable`) and AgentRole (T-REX `AgentRole` / `Roles`) as contract base classes.

The owner lives in global state under the key `owner`, so other apps (the implementation authority) can read it with
`app_global_get_ex`. Agents are boxes `ag` + 32-byte address."""
import abc
from algopy import Account, ARC4Contract, BoxMap, Global, GlobalState, Txn, arc4, subroutine

from smart_contracts.common import errors as err


class Ownable(ARC4Contract, abc.ABC):

    @abc.abstractmethod
    def _concrete(self) -> None:
        """Marks this base as abstract for the compiler; every deployable contract implements it (empty)."""

    def __init__(self) -> None:
        self.owner = GlobalState(Account(), key="owner")

    @subroutine
    def _init_owner(self, owner: Account) -> None:
        assert owner != Global.zero_address, err.ZERO_ADDRESS
        self.owner.value = owner
        arc4.emit("OwnershipTransferred(address,address)", arc4.Address(Global.zero_address), arc4.Address(owner))

    @subroutine
    def only_owner(self) -> None:
        assert Txn.sender == self.owner.value, err.NOT_OWNER

    @arc4.baremethod(allow_actions=["NoOp"])
    def pad(self) -> None:
        """Empty NoOp: lets clients add this app to a transaction group to pool resource references and budget."""

    @arc4.abimethod(readonly=True, name="owner")
    def get_owner(self) -> arc4.Address:
        return arc4.Address(self.owner.value)

    @arc4.abimethod
    def transfer_ownership(self, new_owner: arc4.Address) -> None:
        self.only_owner()
        assert new_owner.native != Global.zero_address, err.ZERO_ADDRESS
        arc4.emit("OwnershipTransferred(address,address)", arc4.Address(self.owner.value), new_owner)
        self.owner.value = new_owner.native

    @arc4.abimethod
    def renounce_ownership(self) -> None:
        self.only_owner()
        arc4.emit("OwnershipTransferred(address,address)", arc4.Address(self.owner.value), arc4.Address(Global.zero_address))
        self.owner.value = Global.zero_address


class AgentRole(Ownable, abc.ABC):
    def __init__(self) -> None:
        super().__init__()
        self.agents = BoxMap(Account, bool, key_prefix=b"ag")

    @subroutine
    def only_agent(self) -> None:
        assert self.agents.get(Txn.sender, default=False), err.NOT_AGENT

    @subroutine
    def _is_agent(self, account: Account) -> bool:
        return self.agents.get(account, default=False)

    @subroutine
    def _add_agent(self, agent: Account) -> None:
        assert agent != Global.zero_address, err.ZERO_ADDRESS
        assert not self._is_agent(agent), err.ALREADY_AGENT
        self.agents[agent] = True
        arc4.emit("AgentAdded(address)", arc4.Address(agent))

    @arc4.abimethod
    def add_agent(self, agent: arc4.Address) -> None:
        self.only_owner()
        self._add_agent(agent.native)

    @arc4.abimethod
    def remove_agent(self, agent: arc4.Address) -> None:
        self.only_owner()
        assert agent.native != Global.zero_address, err.ZERO_ADDRESS
        assert self._is_agent(agent.native), err.NOT_AN_AGENT
        del self.agents[agent.native]
        arc4.emit("AgentRemoved(address)", agent)

    @arc4.abimethod(readonly=True)
    def is_agent(self, agent: arc4.Address) -> bool:
        return self._is_agent(agent.native)
