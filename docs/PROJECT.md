# PayTheFly Inbox — Project Documentation

## Overview

PayTheFly Inbox is a cross-chain smart contract system for automated token collection (sweep). It generates deterministic wallet addresses for each user via CREATE2, allowing users to deposit tokens (ERC20 or native) to pre-computed addresses. A backend operator can then batch-sweep all deposited funds into a single main wallet in one transaction.

The system is deployed on EVM-compatible chains (Ethereum, BSC, etc.) and TRON, sharing 99% of the same contract code.

## Architecture

```
┌──────────────────────────────────────────────────────────────────┐
│                      PayTheFlyInboxFactory                       │
│  (UUPS Proxy + Ownable2Step)                                     │
│                                                                  │
│  - Creates Project contracts via BeaconProxy + CREATE2           │
│  - Manages global fee configuration (feeRate, feeVault)          │
│  - Upgradeable: both Factory (UUPS) and Projects (Beacon)        │
│  - Anti-squatting: salt = keccak256(msg.sender + projectId)      │
└──────────────┬───────────────────────────────────────────────────┘
               │ createProject()
               ▼
┌──────────────────────────────────────────────────────────────────┐
│                    PayTheFlyInboxProject                          │
│  (BeaconProxy, one per merchant)                                 │
│                                                                  │
│  - computeWalletAddress(userId, serialNo) → deterministic addr   │
│  - batchSweep(salts[], token, maxFeeRate) → sweep to mainWallet  │
│  - Admin: setMainWallet, transferAdmin, pause, emergencyWithdraw │
│  - Uses EIP-1153 transient storage for sweep state               │
└──────────────┬───────────────────────────────────────────────────┘
               │ CREATE2 (during sweep)
               ▼
┌──────────────────────────────────────────────────────────────────┐
│                      UniversalSweeper                            │
│  (Ephemeral, pure assembly, no constructor args)                 │
│                                                                  │
│  1. Calls project.sweepConfig() → gets token + wallet            │
│  2. Approves ERC20 to Project (if token != address(0))           │
│  3. Transfers native balance to Project                          │
│  4. Self-destructs (EIP-6780, same-transaction only)             │
│                                                                  │
│  No constructor args → same bytecode → same address on all EVM   │
└──────────────────────────────────────────────────────────────────┘
```

## Core Concepts

### Deterministic Wallet Addresses

Each user gets a unique deposit address computed off-chain:

```
salt = keccak256(projectId + userId + serialNo)
address = CREATE2(0xff, projectContract, salt, keccak256(UniversalSweeper.creationCode))
```

- **projectId**: Unique identifier for the merchant project (bytes32)
- **userId**: Unique identifier for the user (bytes32)
- **serialNo**: Serial number for multiple addresses per user (uint256, default 0)

The address is deterministic — it can be computed before any on-chain transaction. Users send tokens directly to this address.

### Sweep Flow

```
1. Backend calls batchSweep(salts[], token, maxFeeRate)
   │
2. For each salt:
   │  a. Compute wallet address from salt
   │  b. Check balance (skip if zero)
   │  c. Deploy UniversalSweeper at wallet address via CREATE2
   │     - Sweeper reads token from Project via sweepConfig()
   │     - Sweeper approves Project for ERC20 transferFrom
   │     - Sweeper transfers native balance to Project
   │     - Sweeper self-destructs (address reusable next time)
   │  d. Project calls transferFrom to pull ERC20 tokens
   │  e. Emit WalletSwept or SweepFailed event
   │
3. Batch distribution:
   │  a. Calculate fee (if feeRate > 0 and feeVault set)
   │  b. Transfer fee to feeVault
   │  c. Transfer remaining to mainWallet
```

### Address Reuse

After a sweep, the UniversalSweeper self-destructs (EIP-6780). This clears the contract code at the wallet address, allowing a new CREATE2 deployment with the same salt in future sweeps. Users can reuse the same deposit address indefinitely.

### Fee Mechanism

- **feeRate**: Basis points (0-1000, i.e., 0%-10%), configured at Factory level
- **feeVault**: Address receiving fees, configured at Factory level
- **maxFeeRate**: Caller-specified maximum acceptable fee rate (front-running protection)
- Fee is deducted from the total swept amount before distribution to mainWallet

### Anti-Squatting

Project creation uses `salt = keccak256(msg.sender + projectId)`:
- Same wallet + same projectId = same Project address on all chains
- Different wallets cannot squat each other's projectId
- Cross-chain determinism maintained

## Contract Details

### PayTheFlyInboxFactory

| Property | Value |
|----------|-------|
| Proxy | UUPS (ERC1967) |
| Access | Ownable2Step |
| Upgrade | Owner can upgrade Factory (UUPS) and Project impl (Beacon) |

**Owner Functions**:
- `upgradeBeacon(address)` — Upgrade all Project contracts simultaneously
- `setFeeRate(uint256)` — Set global fee rate (max 10%)
- `setFeeVault(address)` — Set fee recipient
- `transferOwnership(address)` — Two-step ownership transfer

### PayTheFlyInboxProject

| Property | Value |
|----------|-------|
| Proxy | BeaconProxy (upgradeable via Factory) |
| Reentrancy | ReentrancyGuardTransient (EIP-1153) |
| Pausable | Yes, admin-controlled |
| Max Batch | 2000 wallets per sweep |

**Admin Functions**:
- `setMainWallet(address)` — Change collection destination
- `transferAdmin(address)` + `acceptAdmin()` — Two-step admin transfer
- `pause()` / `unpause()` — Emergency circuit breaker
- `emergencyWithdraw(address token)` — Recover stuck funds to mainWallet

### UniversalSweeper

| Property | Value |
|----------|-------|
| Size | 104 bytes (pure assembly) |
| Constructor Args | None |
| Lifecycle | Deployed → executes → self-destructs (same transaction) |
| Purpose | Bridge between pre-computed address and Project contract |

### PayTheFlyInboxProjectTron

| Property | Value |
|----------|-------|
| Inheritance | 100% from PayTheFlyInboxProject |
| Override | `_computeAddress()` only — uses `0x41` prefix instead of `0xff` |
| Reason | TRON CREATE2 protocol uses `0x41` prefix |

## Security Features

- **ReentrancyGuardTransient**: Prevents reentrancy during sweep operations
- **Pausable**: Admin can halt all sweep operations in emergency
- **Two-step transfers**: Both admin and owner use two-step transfer pattern
- **Front-running protection**: `maxFeeRate` parameter prevents fee manipulation
- **SafeERC20Universal**: Handles non-standard ERC20 tokens (missing return value, fee-on-transfer)
- **Try/catch per wallet**: A single wallet failure does not revert the entire batch
- **No constructor args on Sweeper**: Ensures cross-chain address consistency

## Supported Chains

| Chain | Factory Address | CREATE2 Prefix |
|-------|----------------|----------------|
| ETH Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | `0xff` |
| BSC Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | `0xff` |
| BSC Testnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | `0xff` |
| TRON Mainnet | `TX6TM8T9ABNn6YEwV23CWRQnKDERfgUyeW` | `0x41` |
| TRON Nile | `TJsC2TfAX1s5WAJaw9txsvb1EcbkN7fGLz` | `0x41` |

## Technology Stack

- Solidity 0.8.28 (viaIR, optimizer runs=100)
- OpenZeppelin Contracts 5.4.0 (Upgradeable)
- EIP-1153 (Transient Storage)
- EIP-6780 (SELFDESTRUCT restriction)
- CREATE2 deterministic deployment
- Beacon Proxy pattern (batch upgrades)
- UUPS Proxy pattern (Factory upgrades)
