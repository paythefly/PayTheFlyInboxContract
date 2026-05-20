// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

interface IPayTheFlyInboxProject {
    event WalletSwept(bytes32 indexed salt, address indexed wallet, address indexed token, uint256 amount);
    event SweepFailed(bytes32 indexed salt, address indexed wallet, bytes reason);
    event AdminTransferStarted(address indexed oldAdmin, address indexed newAdmin);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);
    event MainWalletUpdated(address indexed oldWallet, address indexed newWallet);
    event ProjectPaused();
    event ProjectUnpaused();
    event EmergencyWithdraw(address indexed token, uint256 amount);

    function initialize(
        bytes32 projectId,
        address mainWallet,
        address admin
    ) external;

    function computeWalletAddress(
        bytes32 userId,
        uint256 serialNo
    ) external view returns (address wallet);

    /// @param token ERC20 token address, or address(0) for native tokens
    /// @param maxFeeRate Maximum acceptable fee rate in basis points
    function batchSweep(bytes32[] calldata salts, address token, uint256 maxFeeRate) external;

    function setMainWallet(address newMainWallet) external;

    function transferAdmin(address newAdmin) external;

    function acceptAdmin() external;

    function pause() external;

    function unpause() external;

    function emergencyWithdraw(address token) external;

    function sweepToken() external view returns (address);

    function sweepConfig() external view returns (address token, address wallet);

    function mainWallet() external view returns (address);

    function admin() external view returns (address);

    function pendingAdmin() external view returns (address);
}
