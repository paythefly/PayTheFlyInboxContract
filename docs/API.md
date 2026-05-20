# PayTheFly Inbox — API Reference

## PayTheFlyInboxFactory

### Write Functions

#### `createProject(bytes32 projectId, address mainWallet, address admin) → address project`

Create a new merchant project.

| Parameter | Type | Description |
|-----------|------|-------------|
| projectId | bytes32 | Unique identifier (e.g., `keccak256("my-project")`) |
| mainWallet | address | Destination for swept funds |
| admin | address | Project admin address |

**Returns**: Deployed Project proxy address.

**Access**: Public (anyone can create projects).

**Events**: `ProjectCreated(bytes32 indexed projectId, address project, address creator)`

**Notes**:
- Salt is bound to `msg.sender`: `keccak256(msg.sender + projectId)`
- Same caller + projectId = same address on all chains
- Reverts if project already exists for this caller + projectId

---

#### `upgradeBeacon(address newImplementation)`

Upgrade the Project implementation for all existing projects.

| Parameter | Type | Description |
|-----------|------|-------------|
| newImplementation | address | New Project implementation address |

**Access**: Owner only.

---

#### `setFeeRate(uint256 feeRate_)`

Set the global fee rate.

| Parameter | Type | Description |
|-----------|------|-------------|
| feeRate_ | uint256 | Fee in basis points (100 = 1%, max 1000 = 10%) |

**Access**: Owner only.

**Events**: `FeeRateUpdated(uint256 oldRate, uint256 newRate)`

---

#### `setFeeVault(address feeVault_)`

Set the fee recipient address.

| Parameter | Type | Description |
|-----------|------|-------------|
| feeVault_ | address | Address to receive fees |

**Access**: Owner only.

**Events**: `FeeVaultUpdated(address indexed oldVault, address indexed newVault)`

---

### Read Functions

#### `getProject(address creator, bytes32 projectId) → address`

Get a project address by its creator and projectId.

| Parameter | Type | Description |
|-----------|------|-------------|
| creator | address | The address that called `createProject` |
| projectId | bytes32 | The projectId used during creation |

**Returns**: Project proxy address, or `address(0)` if not found.

---

#### `feeRate() → uint256`

Returns current fee rate in basis points.

#### `feeVault() → address`

Returns current fee vault address.

#### `beacon() → address`

Returns the UpgradeableBeacon address.

---

## PayTheFlyInboxProject

### Write Functions

#### `batchSweep(bytes32[] salts, address token, uint256 maxFeeRate)`

Batch sweep tokens from user wallets to mainWallet.

| Parameter | Type | Description |
|-----------|------|-------------|
| salts | bytes32[] | Array of `keccak256(projectId + userId + serialNo)` |
| token | address | ERC20 token address, or `address(0)` for native |
| maxFeeRate | uint256 | Max acceptable fee rate in basis points (front-running protection) |

**Access**: Public (anyone can trigger sweeps).

**Modifiers**: `whenNotPaused`, `nonReentrant`

**Events**:
- `WalletSwept(bytes32 indexed salt, address indexed wallet, address indexed token, uint256 amount)` — per successful wallet
- `SweepFailed(bytes32 indexed salt, address indexed wallet, bytes reason)` — per failed wallet

**Notes**:
- Max batch size: 2000
- Empty batch reverts with `EmptyBatch()`
- Zero-balance wallets are silently skipped
- Fee is deducted from total and sent to feeVault
- Reverts if `feeRate > maxFeeRate`

**Salt computation** (off-chain):
```javascript
const salt = ethers.keccak256(
  ethers.solidityPacked(
    ["bytes32", "bytes32", "uint256"],
    [projectId, userId, serialNo]
  )
);
```

---

#### `setMainWallet(address newMainWallet)`

Change the sweep destination.

| Parameter | Type | Description |
|-----------|------|-------------|
| newMainWallet | address | New main wallet (cannot be zero) |

**Access**: Admin only.

**Events**: `MainWalletUpdated(address indexed oldWallet, address indexed newWallet)`

---

#### `transferAdmin(address newAdmin)`

Start two-step admin transfer.

| Parameter | Type | Description |
|-----------|------|-------------|
| newAdmin | address | Proposed new admin |

**Access**: Current admin only.

**Events**: `AdminTransferStarted(address indexed oldAdmin, address indexed newAdmin)`

---

#### `acceptAdmin()`

Accept pending admin role.

**Access**: `pendingAdmin` only.

**Events**: `AdminTransferred(address indexed oldAdmin, address indexed newAdmin)`

---

#### `pause()` / `unpause()`

Toggle sweep operations.

**Access**: Admin only.

**Events**: `ProjectPaused()` / `ProjectUnpaused()`

---

#### `emergencyWithdraw(address token)`

Withdraw all tokens stuck in the Project contract to mainWallet.

| Parameter | Type | Description |
|-----------|------|-------------|
| token | address | ERC20 address, or `address(0)` for native |

**Access**: Admin only.

**Events**: `EmergencyWithdraw(address indexed token, uint256 amount)`

---

### Read Functions

#### `computeWalletAddress(bytes32 userId, uint256 serialNo) → address wallet`

Compute the deterministic deposit address for a user.

| Parameter | Type | Description |
|-----------|------|-------------|
| userId | bytes32 | User identifier (e.g., `keccak256("alice")`) |
| serialNo | uint256 | Address serial number (default: 0) |

**Returns**: Deterministic wallet address. User sends tokens here.

**Note**: This is a pure computation — no gas cost, no on-chain state change.

---

#### `projectId() → bytes32`

Returns the project identifier.

#### `mainWallet() → address`

Returns the current main wallet address.

#### `admin() → address`

Returns the current admin address.

#### `pendingAdmin() → address`

Returns the pending admin address (during two-step transfer).

#### `factory() → address`

Returns the Factory contract address.

#### `sweepToken() → address`

Returns the current sweep token (only meaningful during an active sweep; uses transient storage).

#### `sweepConfig() → (address token, address wallet)`

Returns sweep configuration for UniversalSweeper. Called by UniversalSweeper during deployment.

---

## Events Summary

### Factory Events

| Event | Parameters |
|-------|------------|
| `ProjectCreated` | `bytes32 indexed projectId, address project, address creator` |
| `FeeVaultUpdated` | `address indexed oldVault, address indexed newVault` |
| `FeeRateUpdated` | `uint256 oldRate, uint256 newRate` |

### Project Events

| Event | Parameters |
|-------|------------|
| `WalletSwept` | `bytes32 indexed salt, address indexed wallet, address indexed token, uint256 amount` |
| `SweepFailed` | `bytes32 indexed salt, address indexed wallet, bytes reason` |
| `MainWalletUpdated` | `address indexed oldWallet, address indexed newWallet` |
| `AdminTransferStarted` | `address indexed oldAdmin, address indexed newAdmin` |
| `AdminTransferred` | `address indexed oldAdmin, address indexed newAdmin` |
| `ProjectPaused` | — |
| `ProjectUnpaused` | — |
| `EmergencyWithdraw` | `address indexed token, uint256 amount` |

---

## Error Codes

| Error | Condition |
|-------|-----------|
| `NotAdmin()` | Caller is not the project admin |
| `NotPendingAdmin()` | Caller is not the pending admin |
| `OnlySelf()` | Internal function called externally |
| `InvalidMainWallet()` | Main wallet is zero address |
| `ZeroAddress()` | Address parameter is zero |
| `InvalidImplementation()` | Implementation address is zero |
| `ProjectAlreadyExists(bytes32)` | Project with this ID already exists |
| `EmptyBatch()` | Sweep called with empty salts array |
| `BatchSizeExceeded(uint256, uint256)` | Batch size exceeds MAX_BATCH_SWEEP (2000) |
| `FeeRateExceeded(uint256, uint256)` | Fee rate exceeds limit or maxFeeRate |
| `NativeTransferFailed()` | Native token transfer failed |

---

## Constants

| Constant | Value | Description |
|----------|-------|-------------|
| `MAX_BATCH_SWEEP` | 2000 | Maximum wallets per batchSweep call |
| `NATIVE_TOKEN` | `address(0)` | Sentinel for native token (ETH/BNB/TRX) |
| `MAX_FEE_RATE` | 1000 | Maximum fee rate (10%) |
| `BASIS_POINTS` | 10000 | Fee calculation denominator |

---

## Backend Integration Example

### Compute Wallet Address (Off-chain)

```javascript
const { ethers } = require("ethers");

const projectId = ethers.id("my-project");
const userId = ethers.id("user-123");
const serialNo = 0;

// Call on-chain (gas-free view call)
const wallet = await project.computeWalletAddress(userId, serialNo);

// Or compute entirely off-chain
const salt = ethers.keccak256(
  ethers.solidityPacked(
    ["bytes32", "bytes32", "uint256"],
    [projectId, userId, serialNo]
  )
);
const SWEEPER_CODEHASH = "0x1eae6406770cf8ea280ac3402fdfd0fbe5402339be6da7c2be52d755dd137b4a";
const PREFIX = "0xff"; // Use 0x41 for TRON
const wallet = ethers.getCreate2Address(projectAddress, salt, SWEEPER_CODEHASH);
```

### Trigger Sweep

```javascript
const salts = users.map(u =>
  ethers.keccak256(
    ethers.solidityPacked(
      ["bytes32", "bytes32", "uint256"],
      [projectId, ethers.id(u.id), 0]
    )
  )
);
const tokenAddress = "0xdAC17F958D2ee523a2206206994597C13D831ec7"; // USDT
const maxFeeRate = 100; // Accept up to 1% fee

const tx = await project.batchSweep(salts, tokenAddress, maxFeeRate);
const receipt = await tx.wait();

// Parse events
for (const log of receipt.logs) {
  // WalletSwept or SweepFailed
}
```
