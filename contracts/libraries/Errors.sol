// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

library Errors {
    // Factory errors
    error ProjectAlreadyExists(bytes32 projectId);
    error InvalidImplementation();
    error FeeRateExceeded(uint256 rate, uint256 max);

    // Project errors
    error NotAdmin();
    error NotPendingAdmin();
    error OnlySelf();
    error EmptyBatch();
    error InvalidMainWallet();
    error BatchSizeExceeded(uint256 size, uint256 max);
    error NativeTransferFailed();
    error ZeroAddress();
}
