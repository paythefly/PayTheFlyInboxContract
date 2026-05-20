// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice ERC20 that deducts a 1% fee on every transfer
contract MockFeeOnTransferToken is ERC20 {
    uint256 public constant FEE_BPS = 100; // 1%
    uint256 public constant BPS_BASE = 10000;

    constructor() ERC20("Fee Token", "FEE") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function _update(
        address from,
        address to,
        uint256 amount
    ) internal override {
        if (from != address(0) && to != address(0)) {
            uint256 fee = (amount * FEE_BPS) / BPS_BASE;
            uint256 netAmount = amount - fee;
            super._update(from, address(this), fee);
            super._update(from, to, netAmount);
        } else {
            super._update(from, to, amount);
        }
    }
}
