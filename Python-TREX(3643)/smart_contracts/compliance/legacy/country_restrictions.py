"""Port of `compliance/legacy/features/CountryRestrictions.sol`: receivers from restricted countries are refused."""
from algopy import BoxMap, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class CountryRestrictionsCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.restricted = BoxMap(UInt64, bool, key_prefix=b"rc")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def add_country_restriction(self, country: arc4.UInt16) -> None:
        self.only_owner()
        assert not self.restricted.get(country.native, default=False), err.COUNTRY_RESTRICTED
        self.restricted[country.native] = True
        arc4.emit("AddedRestrictedCountry(uint16)", country)

    @arc4.abimethod
    def remove_country_restriction(self, country: arc4.UInt16) -> None:
        self.only_owner()
        assert self.restricted.get(country.native, default=False), err.COUNTRY_NOT_RESTRICTED
        del self.restricted[country.native]
        arc4.emit("RemovedRestrictedCountry(uint16)", country)

    @arc4.abimethod
    def batch_restrict_countries(self, countries: arc4.DynamicArray[arc4.UInt16]) -> None:
        for i in urange(countries.length):
            self.add_country_restriction(countries[i])

    @arc4.abimethod
    def batch_unrestrict_countries(self, countries: arc4.DynamicArray[arc4.UInt16]) -> None:
        for i in urange(countries.length):
            self.remove_country_restriction(countries[i])

    @arc4.abimethod(readonly=True)
    def is_country_restricted(self, country: arc4.UInt16) -> bool:
        return self.restricted.get(country.native, default=False)

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_country_restrictions(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_country_restrictions(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return not self.restricted.get(self.country_of(to.native), default=False)
