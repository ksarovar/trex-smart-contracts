// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.17;

import "../erc3643/compliance/modular/modules/AbstractModule.sol";
import "../erc3643/compliance/modular/IModularCompliance.sol";
import "../erc3643/token/IToken.sol";

/**
 * @title ExampleMaxHoldersModule
 * @notice PROJECT-AUTHORED EXAMPLE - NOT PART OF THE OFFICIAL ERC-3643 PACKAGE.
 *
 * The official ERC-3643 v4.1.3 npm package ships no "maximum token holders" module
 * (only `TestModule` under `compliance/modular/modules`). This contract shows how a custom module
 * plugs into the official `ModularCompliance` by extending the official `AbstractModule`.
 *
 * Rule: a transfer or mint that would create a NEW holder (a wallet whose balance is 0) is refused
 * once the number of holders has reached the limit set for that compliance.
 *
 * Limitations (by design, keep it simple for testing):
 *  - The module must be added before any token is minted, because it counts holders from its hooks.
 *  - Holders are counted per wallet, not per ONCHAINID.
 *  - `forcedTransfer` skips `canTransfer` in the official Token, so an agent can exceed the limit.
 */
contract ExampleMaxHoldersModule is AbstractModule {
    /// compliance => maximum number of holders
    mapping(address => uint256) private _holderLimit;
    /// compliance => current number of holders
    mapping(address => uint256) private _holderCount;

    event HolderLimitSet(address indexed compliance, uint256 limit);

    /// @notice Set the holder limit. Must be called by the compliance itself (via `callModuleFunction`).
    function setHolderLimit(uint256 _limit) external onlyComplianceCall {
        _holderLimit[msg.sender] = _limit;
        emit HolderLimitSet(msg.sender, _limit);
    }

    function getHolderLimit(address _compliance) external view returns (uint256) {
        return _holderLimit[_compliance];
    }

    function getHolderCount(address _compliance) external view returns (uint256) {
        return _holderCount[_compliance];
    }

    /// @dev Hooks run AFTER balances are updated by the Token.
    function moduleTransferAction(address _from, address _to, uint256 _value) external override onlyComplianceCall {
        if (_from == _to) return;
        IToken token = _token(msg.sender);
        if (token.balanceOf(_to) == _value) {
            _holderCount[msg.sender] += 1;
        }
        if (token.balanceOf(_from) == 0) {
            _holderCount[msg.sender] -= 1;
        }
    }

    function moduleMintAction(address _to, uint256 _value) external override onlyComplianceCall {
        if (_token(msg.sender).balanceOf(_to) == _value) {
            _holderCount[msg.sender] += 1;
        }
    }

    function moduleBurnAction(address _from, uint256 /*_value*/) external override onlyComplianceCall {
        if (_token(msg.sender).balanceOf(_from) == 0) {
            _holderCount[msg.sender] -= 1;
        }
    }

    function moduleCheck(address _from, address _to, uint256 /*_value*/, address _compliance)
        external view override returns (bool)
    {
        if (_from == _to) return true;
        if (_token(_compliance).balanceOf(_to) > 0) return true; // not a new holder
        return _holderCount[_compliance] < _holderLimit[_compliance];
    }

    function canComplianceBind(address _compliance) external view override returns (bool) {
        address token = IModularCompliance(_compliance).getTokenBound();
        return token == address(0) || IToken(token).totalSupply() == 0;
    }

    function isPlugAndPlay() external pure override returns (bool) {
        return false;
    }

    function name() external pure override returns (string memory) {
        return "ExampleMaxHoldersModule";
    }

    function _token(address _compliance) private view returns (IToken) {
        return IToken(IModularCompliance(_compliance).getTokenBound());
    }
}
