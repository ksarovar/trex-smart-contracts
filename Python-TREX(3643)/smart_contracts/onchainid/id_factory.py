"""Port of ONCHAINID `factory/IdFactory.sol`: deploys investor and token identities and links wallets to them.

The Identity program is uploaded into a box by the owner (`upload_identity_program`, chunked) and sealed against the
digest the ONCHAINID ImplementationAuthority publishes; identities are created from that program. Salts are
uniqueness keys ("OID"+salt / "Token"+salt), not address derivation (Algorand app ids are sequential).
Fund this app: it pays each identity's minimum balance and box storage (IDENTITY_FUNDING)."""
from algopy import (
    Account, Application, Box, BoxMap, Bytes, Global, GlobalState, TransactionType, Txn, UInt64, arc4, itxn, op, subroutine, urange,
)

from smart_contracts.common import errors as err
from smart_contracts.common.crypto import address_key
from smart_contracts.common.interfaces import Bytes32, IIdentity
from smart_contracts.common.roles import Ownable

CLEAR_PROGRAM = b"\x0b\x81\x01\x43"
IDENTITY_FUNDING = 500_000
MAX_WALLETS = 101
Wallets = arc4.DynamicArray[arc4.Address]


class IdFactory(Ownable):
    def __init__(self) -> None:
        super().__init__()
        self.implementation_authority_app = GlobalState(UInt64(0), key="oid_ia")
        self.program = Box(Bytes, key=b"program")
        self.program_digest = GlobalState(Bytes(), key="program_digest")
        self.salt_taken = BoxMap(Bytes, bool, key_prefix=b"s")
        self.user_identity = BoxMap(Account, UInt64, key_prefix=b"u")
        self.wallets = BoxMap(UInt64, Wallets, key_prefix=b"w")
        self.token_identity = BoxMap(UInt64, UInt64, key_prefix=b"t")
        self.token_address = BoxMap(UInt64, UInt64, key_prefix=b"a")
        self.token_factories = BoxMap(Account, bool, key_prefix=b"f")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, implementation_authority: UInt64, owner: arc4.Address) -> None:
        assert implementation_authority != 0, err.ZERO_ADDRESS
        self._init_owner(owner.native)
        self.implementation_authority_app.value = implementation_authority

    # ------------------------------------------------------------------ identity program

    @arc4.abimethod
    def upload_identity_program(self, offset: UInt64, chunk: arc4.DynamicBytes, total_size: UInt64) -> None:
        self.only_owner()
        if offset == 0:
            if self.program:
                del self.program.value
            self.program_digest.value = Bytes()
            _c = self.program.create(size=total_size)
        self.program.replace(offset, chunk.native)

    @arc4.abimethod
    def seal_identity_program(self) -> None:
        """Check the uploaded program against the ImplementationAuthority's digest and enable deployments."""
        self.only_owner()
        n = self.program.length
        acc = Bytes()
        for start in urange(0, n, 4096):
            acc += op.sha512_256(self.program.extract(start, n - start if n - start < 4096 else UInt64(4096)))
        digest = op.sha512_256(acc)
        expected, exists = op.AppGlobal.get_ex_bytes(Application(self.implementation_authority_app.value), b"implementation")
        assert exists and digest == expected, err.PROGRAM_UNKNOWN
        self.program_digest.value = digest

    # ------------------------------------------------------------------ internals

    @subroutine
    def _deploy_identity(self, salt: Bytes, initial_key: Account) -> UInt64:
        assert self.program_digest.value.length == 32, err.PROGRAM_UNKNOWN
        expected, _e = op.AppGlobal.get_ex_bytes(Application(self.implementation_authority_app.value), b"implementation")
        assert expected == self.program_digest.value, err.PROGRAM_UNKNOWN
        key = op.sha256(salt)
        assert not self.salt_taken.get(key, default=False), err.SALT_TAKEN
        self.salt_taken[key] = True
        n = self.program.length
        op.ITxnCreate.begin()
        op.ITxnCreate.set_type_enum(TransactionType.ApplicationCall)
        for start in urange(0, n, 4096):
            op.ITxnCreate.set_approval_program_pages(self.program.extract(start, n - start if n - start < 4096 else UInt64(4096)))
        op.ITxnCreate.set_clear_state_program_pages(Bytes(CLEAR_PROGRAM))
        op.ITxnCreate.set_global_num_uint(3)
        op.ITxnCreate.set_global_num_byte_slice(1)
        op.ITxnCreate.set_extra_program_pages((n + 4 - 1) // 2048)
        op.ITxnCreate.set_application_args(arc4.arc4_signature("create(address,bool,uint64)void"))
        op.ITxnCreate.set_application_args(initial_key.bytes)
        op.ITxnCreate.set_application_args(arc4.Bool(False).bytes)
        op.ITxnCreate.set_application_args(arc4.UInt64(self.implementation_authority_app.value).bytes)
        op.ITxnCreate.set_fee(0)
        op.ITxnCreate.submit()
        identity = op.ITxn.created_application_id()
        itxn.Payment(receiver=identity.address, amount=IDENTITY_FUNDING, fee=0).submit()
        arc4.abi_call(IIdentity.initialize, app_id=identity, fee=0)
        arc4.emit("Deployed(uint64)", arc4.UInt64(identity.id))
        return identity.id

    @subroutine
    def _link(self, wallet: Account, identity: UInt64) -> None:
        self.user_identity[wallet] = identity
        self.wallets[identity] = Wallets(arc4.Address(wallet))
        arc4.emit("WalletLinked(address,uint64)", arc4.Address(wallet), arc4.UInt64(identity))

    # ------------------------------------------------------------------ creation

    @arc4.abimethod
    def create_identity(self, wallet: arc4.Address, salt: arc4.String) -> UInt64:
        self.only_owner()
        assert wallet.native != Global.zero_address, err.ZERO_ADDRESS
        assert salt.native.bytes.length != 0, err.EMPTY_STRING
        assert self.user_identity.get(wallet.native, default=UInt64(0)) == 0, err.WALLET_LINKED
        identity = self._deploy_identity(Bytes(b"OID") + salt.native.bytes, wallet.native)
        self._link(wallet.native, identity)
        return identity

    @arc4.abimethod
    def create_identity_with_management_keys(self, wallet: arc4.Address, salt: arc4.String,
                                             management_keys: arc4.DynamicArray[Bytes32]) -> UInt64:
        self.only_owner()
        assert wallet.native != Global.zero_address, err.ZERO_ADDRESS
        assert salt.native.bytes.length != 0, err.EMPTY_STRING
        assert self.user_identity.get(wallet.native, default=UInt64(0)) == 0, err.WALLET_LINKED
        assert management_keys.length > 0, err.EMPTY_KEYS
        identity = self._deploy_identity(Bytes(b"OID") + salt.native.bytes, Global.current_application_address)
        wallet_key = address_key(wallet.bytes)
        for i in urange(management_keys.length):
            assert management_keys[i].bytes != wallet_key, err.WALLET_IN_KEYS
            arc4.abi_call(IIdentity.add_key, management_keys[i].copy(), arc4.UInt64(1), arc4.UInt64(1), app_id=identity, fee=0)
        arc4.abi_call(IIdentity.remove_key, Bytes32.from_bytes(address_key(Global.current_application_address.bytes)), arc4.UInt64(1),
                      app_id=identity, fee=0)
        self._link(wallet.native, identity)
        return identity

    @arc4.abimethod
    def create_token_identity(self, token: arc4.UInt64, token_owner: arc4.Address, salt: arc4.String) -> UInt64:
        assert self.token_factories.get(Txn.sender, default=False) or Txn.sender == self.owner.value, err.ONLY_FACTORY_OR_OWNER
        assert token.native != 0 and token_owner.native != Global.zero_address, err.ZERO_ADDRESS
        assert salt.native.bytes.length != 0, err.EMPTY_STRING
        assert self.token_identity.get(token.native, default=UInt64(0)) == 0, err.TOKEN_LINKED
        identity = self._deploy_identity(Bytes(b"Token") + salt.native.bytes, token_owner.native)
        self.token_identity[token.native] = identity
        self.token_address[identity] = token.native
        arc4.emit("TokenLinked(uint64,uint64)", token, arc4.UInt64(identity))
        return identity

    # ------------------------------------------------------------------ wallets

    @arc4.abimethod
    def link_wallet(self, new_wallet: arc4.Address) -> None:
        assert new_wallet.native != Global.zero_address, err.ZERO_ADDRESS
        identity = self.user_identity.get(Txn.sender, default=UInt64(0))
        assert identity != 0, err.WALLET_NOT_LINKED
        assert self.user_identity.get(new_wallet.native, default=UInt64(0)) == 0, err.NEW_WALLET_LINKED
        wallets = self.wallets.get(identity, default=Wallets()).copy()
        assert wallets.length < MAX_WALLETS, err.MAX_WALLETS
        wallets.append(new_wallet)
        del self.wallets[identity]
        self.wallets[identity] = wallets.copy()
        self.user_identity[new_wallet.native] = identity
        arc4.emit("WalletLinked(address,uint64)", new_wallet, arc4.UInt64(identity))

    @arc4.abimethod
    def unlink_wallet(self, old_wallet: arc4.Address) -> None:
        assert old_wallet.native != Global.zero_address, err.ZERO_ADDRESS
        assert old_wallet.native != Txn.sender, err.UNLINK_SELF
        identity = self.user_identity.get(Txn.sender, default=UInt64(0))
        assert identity != 0 and identity == self.user_identity.get(old_wallet.native, default=UInt64(0)), err.ONLY_LINKED_UNLINK
        del self.user_identity[old_wallet.native]
        wallets = self.wallets[identity].copy()
        rest = Wallets()
        for i in urange(wallets.length):
            if wallets[i] != old_wallet:
                rest.append(wallets[i])
        del self.wallets[identity]
        self.wallets[identity] = rest.copy()
        arc4.emit("WalletUnlinked(address,uint64)", old_wallet, arc4.UInt64(identity))

    # ------------------------------------------------------------------ token factories

    @arc4.abimethod
    def add_token_factory(self, factory: arc4.Address) -> None:
        self.only_owner()
        assert factory.native != Global.zero_address, err.ZERO_ADDRESS
        assert not self.token_factories.get(factory.native, default=False), err.ALREADY_FACTORY
        self.token_factories[factory.native] = True
        arc4.emit("TokenFactoryAdded(address)", factory)

    @arc4.abimethod
    def remove_token_factory(self, factory: arc4.Address) -> None:
        self.only_owner()
        assert factory.native != Global.zero_address, err.ZERO_ADDRESS
        assert self.token_factories.get(factory.native, default=False), err.NOT_FACTORY
        del self.token_factories[factory.native]
        arc4.emit("TokenFactoryRemoved(address)", factory)

    # ------------------------------------------------------------------ views

    @arc4.abimethod(readonly=True)
    def get_identity(self, wallet: arc4.Address) -> UInt64:
        return self.user_identity.get(wallet.native, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def get_wallets(self, identity: UInt64) -> Wallets:
        return self.wallets.get(identity, default=Wallets()).copy()

    @arc4.abimethod(readonly=True)
    def get_token(self, identity: UInt64) -> UInt64:
        return self.token_address.get(identity, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def get_token_identity(self, token: UInt64) -> UInt64:
        return self.token_identity.get(token, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def is_token_factory(self, factory: arc4.Address) -> bool:
        return self.token_factories.get(factory.native, default=False)

    @arc4.abimethod(readonly=True)
    def is_salt_taken(self, salt: arc4.String) -> bool:
        return self.salt_taken.get(op.sha256(salt.native.bytes), default=False)

    @arc4.abimethod(readonly=True)
    def implementation_authority(self) -> UInt64:
        return self.implementation_authority_app.value
