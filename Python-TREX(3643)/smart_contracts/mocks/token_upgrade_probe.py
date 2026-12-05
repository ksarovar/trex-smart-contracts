"""TEST-ONLY "next version" of the Token (never deployed outside a local network): the full Token plus one new
method. The test-suite publishes it as a new T-REX version, upgrades a live token in place, checks that balances,
roles and the ASA survive, then rolls back."""
from algopy import arc4

from smart_contracts.token.token import Token


class TokenUpgradeProbe(Token):
    @arc4.abimethod(readonly=True)
    def probe_version(self) -> arc4.String:
        return arc4.String("probe-v2")
