// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

library Constants {
    uint256 constant MAX_BATCH_SWEEP = 2000;
    address constant NATIVE_TOKEN = address(0);
    uint256 constant MAX_FEE_RATE = 1000; // 10%
    uint256 constant BASIS_POINTS = 10000;
}
