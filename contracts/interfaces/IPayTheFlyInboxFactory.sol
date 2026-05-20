// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

interface IPayTheFlyInboxFactory {
    event ProjectCreated(bytes32 indexed projectId, address project, address creator);
    event FeeVaultUpdated(address indexed oldVault, address indexed newVault);
    event FeeRateUpdated(uint256 oldRate, uint256 newRate);

    function createProject(
        bytes32 projectId,
        address mainWallet,
        address admin
    ) external returns (address project);

    function getProject(address creator, bytes32 projectId) external view returns (address);

    function upgradeBeacon(address newImplementation) external;

    function setFeeVault(address feeVault) external;

    function setFeeRate(uint256 feeRate) external;

    function feeVault() external view returns (address);

    function feeRate() external view returns (uint256);
}
