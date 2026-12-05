// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.17;

import "../erc3643/compliance/modular/modules/AbstractModule.sol";
import "../erc3643/token/IToken.sol";

/**
 * @title ReentrantAttackModule
 * @notice TEST-ONLY ADVERSARIAL CONTRACT - NOT PART OF THE OFFICIAL ERC-3643 PACKAGE.
 *
 * A malicious compliance module that, from inside the Token -> Compliance -> Module hook chain,
 * tries to re-enter privileged Token functions (mint / forcedTransfer / burn / transfer).
 * Each attempt is wrapped in try/catch so the outer operation completes and the test can read
 * which re-entrant calls succeeded. It is used by the security test-suite only.
 */
contract ReentrantAttackModule is AbstractModule {
    enum Attack { NONE, MINT, FORCED_TRANSFER, BURN, TRANSFER }

    IToken public token;
    Attack public attack;
    address public victim;
    address public beneficiary;

    uint256 public attempts;
    uint256 public successes;
    string public lastRevertReason;

    function configure(IToken _token, Attack _attack, address _victim, address _beneficiary) external {
        token = _token;
        attack = _attack;
        victim = _victim;
        beneficiary = _beneficiary;
    }

    function moduleTransferAction(address, address, uint256) external override onlyComplianceCall { _attack(); }
    function moduleMintAction(address, uint256) external override onlyComplianceCall { _attack(); }
    function moduleBurnAction(address, uint256) external override onlyComplianceCall { _attack(); }

    function moduleCheck(address, address, uint256, address) external pure override returns (bool) { return true; }
    function canComplianceBind(address) external pure override returns (bool) { return true; }
    function isPlugAndPlay() external pure override returns (bool) { return true; }
    function name() external pure override returns (string memory) { return "ReentrantAttackModule"; }

    function _attack() private {
        if (attack == Attack.NONE || address(token) == address(0)) return;
        Attack current = attack;
        attack = Attack.NONE; // one attempt per hook, avoid unbounded recursion
        attempts += 1;
        bool ok;
        if (current == Attack.MINT) {
            try token.mint(beneficiary, 1_000_000) { ok = true; } catch Error(string memory r) { lastRevertReason = r; }
        } else if (current == Attack.FORCED_TRANSFER) {
            try token.forcedTransfer(victim, beneficiary, 1) returns (bool) { ok = true; } catch Error(string memory r) { lastRevertReason = r; }
        } else if (current == Attack.BURN) {
            try token.burn(victim, 1) { ok = true; } catch Error(string memory r) { lastRevertReason = r; }
        } else if (current == Attack.TRANSFER) {
            try token.transfer(beneficiary, 1) returns (bool) { ok = true; } catch Error(string memory r) { lastRevertReason = r; }
        }
        if (ok) successes += 1;
    }
}
