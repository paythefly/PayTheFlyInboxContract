// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IPayTheFlyInboxProject} from "./interfaces/IPayTheFlyInboxProject.sol";
import {IPayTheFlyInboxFactory} from "./interfaces/IPayTheFlyInboxFactory.sol";
import {UniversalSweeper} from "./UniversalSweeper.sol";
import {SafeERC20Universal} from "./libraries/SafeERC20Universal.sol";
import {Constants} from "./libraries/Constants.sol";
import {Errors} from "./libraries/Errors.sol";

/// @title PayTheFlyInboxProject
/// @notice Per-merchant project contract managing wallet addresses, sweep operations, and admin governance.
/// @dev Deployed as BeaconProxy via Factory. Uses EIP-1153 transient storage for sweep state and reentrancy guard.
///      Depends on UniversalSweeper's creationCode for CREATE2 address computation.
///      UniversalSweeper uses selfdestruct which requires EIP-6780 same-transaction semantics.
///      Verify selfdestruct behavior before deploying to new chains (especially L2/zkEVM).
///      NOTE: ERC20 sweep will also transfer any native token balance from wallet addresses
///      to this contract (via UniversalSweeper). These native tokens are not tracked in events
///      but can be recovered via native sweep or emergencyWithdraw.
contract PayTheFlyInboxProject is
    Initializable,
    ReentrancyGuardTransient,
    PausableUpgradeable,
    IPayTheFlyInboxProject
{
    using SafeERC20Universal for IERC20;

    bytes32 public projectId;
    address public mainWallet;
    address public admin;
    address public factory;
    address public pendingAdmin;

    // Transient storage slot for UniversalSweeper to read during sweep (EIP-1153)
    bytes32 private constant _SWEEP_TOKEN_SLOT = keccak256("PayTheFlyInbox.sweepToken");

    // Storage gap for future upgrades
    uint256[45] private __gap;

    modifier onlyAdmin() {
        if (msg.sender != admin) revert Errors.NotAdmin();
        _;
    }

    modifier onlySelf() {
        if (msg.sender != address(this)) revert Errors.OnlySelf();
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        bytes32 projectId_,
        address mainWallet_,
        address admin_
    ) external initializer {
        if (mainWallet_ == address(0)) revert Errors.InvalidMainWallet();
        if (admin_ == address(0)) revert Errors.ZeroAddress();

        __Pausable_init();

        projectId = projectId_;
        mainWallet = mainWallet_;
        admin = admin_;
        factory = msg.sender;
    }

    // ──────────────── Address Computation ────────────────

    function computeWalletAddress(
        bytes32 userId,
        uint256 serialNo
    ) public view returns (address wallet) {
        bytes32 salt = keccak256(abi.encodePacked(projectId, userId, serialNo));
        wallet = _computeAddress(salt);
    }

    // ──────────────── Sweep Operations ────────────────

    /// @notice Batch sweep tokens from user wallets to mainWallet
    /// @param salts Array of keccak256(projectId + userId + serialNo) values
    /// @param token ERC20 token address, or address(0) for native tokens
    /// @param maxFeeRate Maximum acceptable fee rate in basis points (front-running protection)
    function batchSweep(
        bytes32[] calldata salts,
        address token,
        uint256 maxFeeRate
    ) external whenNotPaused nonReentrant {
        // [I-3 fix] Reject empty batch
        if (salts.length == 0) revert Errors.EmptyBatch();
        if (salts.length > Constants.MAX_BATCH_SWEEP)
            revert Errors.BatchSizeExceeded(salts.length, Constants.MAX_BATCH_SWEEP);

        // Write sweep token to transient storage (EIP-1153)
        _tstore(token);

        // Read fee config once
        IPayTheFlyInboxFactory f = IPayTheFlyInboxFactory(factory);
        uint256 feeRate = f.feeRate();
        address vault = f.feeVault();
        bool chargeFee = feeRate > 0 && vault != address(0);

        // Front-running protection
        if (feeRate > maxFeeRate) revert Errors.FeeRateExceeded(feeRate, maxFeeRate);

        bool isNative = token == Constants.NATIVE_TOKEN;
        uint256 totalSwept;
        uint256 len = salts.length;

        // For native sweep, use balance diff for accurate totalSwept
        uint256 projectBalBefore;
        if (isNative) {
            projectBalBefore = address(this).balance;
        }

        for (uint256 i; i < len; ) {
            address wallet = _computeAddress(salts[i]);

            if (isNative) {
                uint256 walletBal = wallet.balance;
                if (walletBal > 0) {
                    try this._sweepNativeWallet(salts[i]) {
                        // [L-1 fix] Use walletBal recorded before deploy for event accuracy
                        emit WalletSwept(salts[i], wallet, Constants.NATIVE_TOKEN, walletBal);
                    } catch (bytes memory reason) {
                        emit SweepFailed(salts[i], wallet, reason);
                    }
                }
            } else {
                uint256 bal = IERC20(token).balanceOf(wallet);
                if (bal > 0) {
                    try this._sweepERC20Wallet(salts[i], token, bal) returns (uint256 received) {
                        totalSwept += received;
                        emit WalletSwept(salts[i], wallet, token, received);
                    } catch (bytes memory reason) {
                        emit SweepFailed(salts[i], wallet, reason);
                    }
                }
            }

            unchecked { ++i; }
        }

        // For native, calculate totalSwept from actual balance change (accurate even with MEV)
        if (isNative) {
            totalSwept = address(this).balance - projectBalBefore;
        }

        // Batch distribute: one transfer to mainWallet + one to vault
        if (totalSwept > 0) {
            uint256 fee = chargeFee ? (totalSwept * feeRate) / Constants.BASIS_POINTS : 0;

            if (isNative) {
                uint256 net = totalSwept - fee;
                if (net > 0) {
                    (bool ok, ) = mainWallet.call{value: net}("");
                    if (!ok) revert Errors.NativeTransferFailed();
                }
                if (fee > 0) {
                    (bool ok2, ) = vault.call{value: fee}("");
                    if (!ok2) revert Errors.NativeTransferFailed();
                }
            } else {
                // Transfer fee first, then remaining balance to mainWallet
                if (fee > 0) {
                    IERC20(token).safeTransfer(vault, fee);
                }
                uint256 remaining = IERC20(token).balanceOf(address(this));
                if (remaining > 0) {
                    IERC20(token).safeTransfer(mainWallet, remaining);
                }
            }
        }

        // Clear transient storage
        _tstore(address(0));
    }

    /// @dev External helper for try/catch — deploys sweeper and transfers ERC20
    function _sweepERC20Wallet(
        bytes32 salt,
        address token,
        uint256 bal
    ) external onlySelf returns (uint256 received) {
        _deploySweeper(salt);
        uint256 before = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransferFrom(_computeAddress(salt), address(this), bal);
        received = IERC20(token).balanceOf(address(this)) - before;
    }

    /// @dev External helper for try/catch — deploys sweeper for native token
    function _sweepNativeWallet(bytes32 salt) external onlySelf {
        _deploySweeper(salt);
    }

    /// @notice Returns the current sweep token (read by UniversalSweeper via transient storage)
    function sweepToken() external view returns (address result) {
        bytes32 slot = _SWEEP_TOKEN_SLOT;
        assembly {
            result := tload(slot)
        }
    }

    /// @notice Returns sweep config for UniversalSweeper: token + destination
    /// @dev Destination is always address(this) — Project accumulates then distributes
    function sweepConfig() external view returns (address token, address wallet) {
        bytes32 slot = _SWEEP_TOKEN_SLOT;
        assembly {
            token := tload(slot)
        }
        wallet = address(this);
    }

    // ──────────────── Admin Operations ────────────────

    function setMainWallet(address newMainWallet) external onlyAdmin {
        if (newMainWallet == address(0)) revert Errors.InvalidMainWallet();
        address oldWallet = mainWallet;
        mainWallet = newMainWallet;
        emit MainWalletUpdated(oldWallet, newMainWallet);
    }

    /// @notice Start two-step admin transfer
    function transferAdmin(address newAdmin) external onlyAdmin {
        if (newAdmin == address(0)) revert Errors.ZeroAddress();
        pendingAdmin = newAdmin;
        emit AdminTransferStarted(admin, newAdmin);
    }

    /// @notice Accept admin role (must be called by pendingAdmin)
    function acceptAdmin() external {
        if (msg.sender != pendingAdmin) revert Errors.NotPendingAdmin();
        address oldAdmin = admin;
        admin = pendingAdmin;
        pendingAdmin = address(0);
        emit AdminTransferred(oldAdmin, msg.sender);
    }

    function pause() external onlyAdmin {
        _pause();
        emit ProjectPaused();
    }

    function unpause() external onlyAdmin {
        _unpause();
        emit ProjectUnpaused();
    }

    function emergencyWithdraw(address token) external onlyAdmin {
        if (token == Constants.NATIVE_TOKEN) {
            uint256 balance = address(this).balance;
            if (balance > 0) {
                (bool success, ) = mainWallet.call{value: balance}("");
                if (!success) revert Errors.NativeTransferFailed();
                emit EmergencyWithdraw(token, balance);
            }
        } else {
            uint256 balance = IERC20(token).balanceOf(address(this));
            if (balance > 0) {
                IERC20(token).safeTransfer(mainWallet, balance);
                emit EmergencyWithdraw(token, balance);
            }
        }
    }

    // ──────────────── Internal ────────────────

    /// @dev Write to transient storage (EIP-1153)
    function _tstore(address value) private {
        bytes32 slot = _SWEEP_TOKEN_SLOT;
        assembly {
            tstore(slot, value)
        }
    }

    /// @dev Deploy UniversalSweeper via assembly CREATE2, returns deployed address
    function _deploySweeper(bytes32 salt) private returns (address wallet) {
        bytes memory bytecode = type(UniversalSweeper).creationCode;
        assembly {
            wallet := create2(0, add(bytecode, 0x20), mload(bytecode), salt)
            if iszero(wallet) { revert(0, 0) }
        }
    }

    /// @dev Compute CREATE2 address for a given salt
    function _computeAddress(bytes32 salt) internal view virtual returns (address) {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(this),
                            salt,
                            keccak256(type(UniversalSweeper).creationCode)
                        )
                    )
                )
            )
        );
    }

    // Allow receiving native tokens
    receive() external payable {}
}
