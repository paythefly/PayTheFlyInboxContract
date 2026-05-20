// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @title UniversalSweeper
/// @notice Ephemeral contract deployed at user wallet addresses during sweep.
///         Pure assembly constructor: calls sweepConfig() on deployer (Project) to get
///         token + mainWallet in a single external call. Approves ERC20 if applicable,
///         transfers native balance, then self-destructs.
///         No constructor arguments — ensures cross-chain address consistency via CREATE2.
contract UniversalSweeper {
    constructor() {
        assembly {
            // ── 1. Call project.sweepConfig() → (address token, address wallet) ──
            // selector: bytes4(keccak256("sweepConfig()")) = 0xceec453f
            mstore(0x00, 0xceec453f00000000000000000000000000000000000000000000000000000000)
            if iszero(staticcall(gas(), caller(), 0x00, 0x04, 0x00, 0x40)) {
                revert(0, 0)
            }
            let token := mload(0x00)
            let wallet := mload(0x20)

            // ── 2. If token != address(0): approve(caller(), type(uint256).max) ──
            if token {
                // selector: keccak256("approve(address,uint256)") = 0x095ea7b3
                mstore(0x00, 0x095ea7b300000000000000000000000000000000000000000000000000000000)
                mstore(0x04, caller())
                mstore(0x24, not(0)) // type(uint256).max
                // [M-5 fix] Only check call success, ignore return value
                // approve() that fails will revert internally; buggy tokens
                // that return false despite success are handled gracefully
                if iszero(call(gas(), token, 0, 0x00, 0x44, 0x00, 0x00)) {
                    revert(0, 0)
                }
            }

            // ── 3. If balance > 0: transfer native to wallet ──
            let bal := selfbalance()
            if bal {
                if iszero(call(gas(), wallet, bal, 0, 0, 0, 0)) {
                    revert(0, 0)
                }
            }

            // ── 4. selfdestruct(wallet) ──
            selfdestruct(wallet)
        }
    }
}
