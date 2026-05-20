// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {Ownable2StepUpgradeable} from "@openzeppelin/contracts-upgradeable/access/Ownable2StepUpgradeable.sol";
import {UpgradeableBeacon} from "@openzeppelin/contracts/proxy/beacon/UpgradeableBeacon.sol";
import {BeaconProxy} from "@openzeppelin/contracts/proxy/beacon/BeaconProxy.sol";
import {IPayTheFlyInboxFactory} from "./interfaces/IPayTheFlyInboxFactory.sol";
import {IPayTheFlyInboxProject} from "./interfaces/IPayTheFlyInboxProject.sol";
import {Errors} from "./libraries/Errors.sol";
import {Constants} from "./libraries/Constants.sol";

contract PayTheFlyInboxFactory is
    UUPSUpgradeable,
    Ownable2StepUpgradeable,
    IPayTheFlyInboxFactory
{
    UpgradeableBeacon private _beacon;
    address private _feeVault;
    uint256 private _feeRate; // basis points, e.g. 100 = 1%, default 0
    mapping(bytes32 => address) public projects;

    uint256[46] private __gap;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address projectImplementation,
        address owner_
    ) external initializer {
        if (projectImplementation == address(0)) revert Errors.InvalidImplementation();
        if (owner_ == address(0)) revert Errors.ZeroAddress();

        __Ownable_init(owner_);
        __Ownable2Step_init();

        _beacon = new UpgradeableBeacon(projectImplementation, address(this));
    }

    // ──────────────── Project Creation ────────────────

    function createProject(
        bytes32 projectId,
        address mainWallet,
        address admin
    ) external returns (address project) {
        // Bind salt to msg.sender: prevents cross-chain squatting,
        // same wallet + same projectId = same address on all chains
        bytes32 salt = keccak256(abi.encodePacked(msg.sender, projectId));

        if (projects[salt] != address(0))
            revert Errors.ProjectAlreadyExists(projectId);

        bytes memory initData = abi.encodeCall(
            IPayTheFlyInboxProject.initialize,
            (projectId, mainWallet, admin)
        );

        project = address(
            new BeaconProxy{salt: salt}(address(_beacon), initData)
        );

        projects[salt] = project;
        emit ProjectCreated(projectId, project, msg.sender);
    }

    // ──────────────── View Functions ────────────────

    /// @notice Get project address by creator and projectId
    function getProject(address creator, bytes32 projectId) external view returns (address) {
        bytes32 salt = keccak256(abi.encodePacked(creator, projectId));
        return projects[salt];
    }

    function feeVault() external view returns (address) {
        return _feeVault;
    }

    function feeRate() external view returns (uint256) {
        return _feeRate;
    }

    function beacon() external view returns (address) {
        return address(_beacon);
    }

    // ──────────────── Owner Functions ────────────────

    function upgradeBeacon(address newImplementation) external onlyOwner {
        if (newImplementation == address(0)) revert Errors.InvalidImplementation();
        _beacon.upgradeTo(newImplementation);
    }

    function setFeeVault(address feeVault_) external onlyOwner {
        address old = _feeVault;
        _feeVault = feeVault_;
        emit FeeVaultUpdated(old, feeVault_);
    }

    function setFeeRate(uint256 feeRate_) external onlyOwner {
        if (feeRate_ > Constants.MAX_FEE_RATE)
            revert Errors.FeeRateExceeded(feeRate_, Constants.MAX_FEE_RATE);
        uint256 old = _feeRate;
        _feeRate = feeRate_;
        emit FeeRateUpdated(old, feeRate_);
    }

    // ──────────────── UUPS ────────────────

    function _authorizeUpgrade(address) internal override onlyOwner {}
}
