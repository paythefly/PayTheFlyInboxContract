// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {PayTheFlyInboxProject} from "../PayTheFlyInboxProject.sol";
import {UniversalSweeper} from "../UniversalSweeper.sol";

/// @title PayTheFlyInboxProject (TRON version)
/// @notice Inherits 100% of EVM logic. Only difference: TRON CREATE2 uses 0x41 prefix instead of 0xff.
///         All other features (tstore/tload, ReentrancyGuardTransient, selfdestruct, staticcall)
///         are supported on TRON mainnet (GreatVoyage-v4.8.0+ / Cancun).
contract PayTheFlyInboxProjectTron is PayTheFlyInboxProject {
    /// @dev Override: TRON CREATE2 address uses 0x41 prefix (not 0xff like Ethereum)
    function _computeAddress(bytes32 salt) internal view override returns (address) {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0x41),
                            address(this),
                            salt,
                            keccak256(type(UniversalSweeper).creationCode)
                        )
                    )
                )
            )
        );
    }
}
