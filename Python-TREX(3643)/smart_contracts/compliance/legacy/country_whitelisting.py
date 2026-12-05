"""Port of `compliance/legacy/features/CountryWhitelisting.sol`: only receivers from whitelisted countries are accepted."""
from algopy import BoxMap, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class CountryWhitelistingCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.whitelisted = BoxMap(UInt64, bool, key_prefix=b"wc")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def whitelist_country(self, country: arc4.UInt16) -> None:
        self.only_owner()
        assert not self.whitelisted.get(country.native, default=False), err.COUNTRY_WHITELISTED
        self.whitelisted[country.native] = True
        arc4.emit("WhitelistedCountry(uint16)", country)

    @arc4.abimethod
    def un_whitelist_country(self, country: arc4.UInt16) -> None:
        self.only_owner()
        assert self.whitelisted.get(country.native, default=False), err.COUNTRY_NOT_WHITELISTED
        del self.whitelisted[country.native]
        arc4.emit("UnWhitelistedCountry(uint16)", country)

    @arc4.abimethod
    def batch_whitelist_countries(self, countries: arc4.DynamicArray[arc4.UInt16]) -> None:
        for i in urange(countries.length):
            self.whitelist_country(countries[i])

    @arc4.abimethod
    def batch_un_whitelist_countries(self, countries: arc4.DynamicArray[arc4.UInt16]) -> None:
        for i in urange(countries.length):
            self.un_whitelist_country(countries[i])

    @arc4.abimethod(readonly=True)
    def is_country_whitelisted(self, country: arc4.UInt16) -> bool:
        return self.whitelisted.get(country.native, default=False)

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
        return self.compliance_check_on_country_whitelisting(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_country_whitelisting(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.whitelisted.get(self.country_of(to.native), default=False)
