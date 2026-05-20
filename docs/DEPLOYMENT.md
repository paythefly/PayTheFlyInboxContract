# PayTheFly Inbox — Deployment Guide

## Prerequisites

- Node.js >= 18
- Hardhat with dependencies installed (`npm install`)
- Private keys configured via `npx hardhat vars set`

### Required Hardhat Variables

```bash
npx hardhat vars set PRODUCT_KEY          # EVM deployer private key
npx hardhat vars set TRON_DEVELOPMENT_KEY # TRON deployer private key
```

## Compilation

### EVM Chains (Ethereum, BSC, Polygon, etc.)

```bash
npx hardhat compile
# Compiles with evmVersion: cancun, optimizer: 100 runs, viaIR: true
```

### TRON

TRON uses the same cancun-compiled artifacts as EVM. No separate compilation needed.

## Deployment

### EVM Chains — Deterministic Deployment

All EVM chains share the same Factory address via CREATE2 deterministic deployment.

```bash
npx hardhat run scripts/deploy/deployFactoryDeterministic.js --network <network>
```

Supported networks: `mainnet`, `bsc`, `bscTestnet`, `sepolia`, `polygon`

**Result**: Factory always deploys to `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` (same on all EVM chains).

**Prerequisites for deterministic deployment**:
1. The deployer address `0x831C1B82a8f5D538990759432Ea95417F2D19f02` must have sufficient ETH/BNB
2. The CREATE2 deployer proxy at `0x4e59b44847b379578588920cA78FbF26c0B4956C` must exist on the target chain

### TRON — Standard Deployment

```bash
TRON_NETWORK=mainnet TRON_PRIVATE_KEY=<key> node scripts/deploy/deployTron.js
# Or for testnet:
TRON_NETWORK=nile TRON_PRIVATE_KEY=<key> node scripts/deploy/deployTron.js
```

**Available networks**: `mainnet`, `nile`, `shasta`, `local`

The script deploys:
1. `PayTheFlyInboxProjectTron` (implementation)
2. `PayTheFlyInboxFactory` (implementation)
3. `ERC1967Proxy` pointing to Factory (proxy)

Factory is initialized with ProjectTron as the beacon implementation.

## Deployed Addresses

### EVM Chains

| Chain | Factory | Chain ID |
|-------|---------|----------|
| ETH Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | 1 |
| BSC Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | 56 |
| BSC Testnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` | 97 |

**Owner**: `0x831C1B82a8f5D538990759432Ea95417F2D19f02`

### TRON

| Network | Factory |
|---------|---------|
| Mainnet | `TX6TM8T9ABNn6YEwV23CWRQnKDERfgUyeW` |
| Nile Testnet | `TJsC2TfAX1s5WAJaw9txsvb1EcbkN7fGLz` |

**Owner**: `TQD174ms4N23tWLPTLuedHWVHkPb6nTino`

### Shared Parameters

| Parameter | Value |
|-----------|-------|
| UniversalSweeper codeHash | `0x1eae6406770cf8ea280ac3402fdfd0fbe5402339be6da7c2be52d755dd137b4a` |
| EVM CREATE2 prefix | `0xff` |
| TRON CREATE2 prefix | `0x41` |

## Post-Deployment Setup

### 1. Create a Project

```javascript
// EVM
const projectId = ethers.id("my-merchant");
const tx = await factory.createProject(projectId, mainWalletAddr, adminAddr);

// TRON
await tronWeb.transactionBuilder.triggerSmartContract(
  factoryAddr, "createProject(bytes32,address,address)",
  { feeLimit: 1000000000 },
  [
    { type: "bytes32", value: projectId },
    { type: "address", value: mainWalletHex },
    { type: "address", value: adminHex }
  ],
  deployerBase58
);
```

### 2. Configure Fees (Optional)

```javascript
await factory.setFeeRate(100);              // 1%
await factory.setFeeVault(vaultAddress);
```

### 3. Verify Contracts (EVM Only)

```bash
npx hardhat verify --network bsc <factory_impl_address>
npx hardhat verify --network bsc <project_impl_address>
```

## Upgrade Procedures

### Upgrade All Projects (Beacon Upgrade)

Upgrades all existing Project proxies simultaneously:

```javascript
// Deploy new implementation
const NewProject = await ethers.getContractFactory("PayTheFlyInboxProject");
const newImpl = await NewProject.deploy();

// Upgrade beacon
await factory.upgradeBeacon(newImpl.address);
```

### Upgrade Factory (UUPS)

```javascript
const NewFactory = await ethers.getContractFactory("PayTheFlyInboxFactory");
const newImpl = await NewFactory.deploy();

// Factory has _authorizeUpgrade restricted to owner
await factory.upgradeToAndCall(newImpl.address, "0x");
```

## Chain-Specific Notes

### EVM Chains

- **Compiler**: Solidity 0.8.28, evmVersion: cancun
- **Required EVM features**: EIP-1153 (transient storage), EIP-6780 (selfdestruct restriction), CREATE2
- **Verify support** before deploying to new L2/zkEVM chains

### TRON

- **Compiler**: Same cancun artifacts (TRON mainnet supports Cancun since GreatVoyage-v4.8.0)
- **Key difference**: `PayTheFlyInboxProjectTron` overrides `_computeAddress` with `0x41` prefix
- **Factory**: Uses the standard `PayTheFlyInboxFactory` (no TRON-specific version needed)
- **UniversalSweeper**: Shared with EVM (no TRON-specific version needed)
- **Fee limit**: TRON transactions require `feeLimit` parameter (max 1000 TRX on testnet)
- **Local testing**: TRE Docker image (v4.7.3) does NOT support Cancun; use Nile testnet for testing

## Testing

### EVM Unit Tests

```bash
npx hardhat test
# 49 tests covering all functionality
```

### TRON E2E (Nile Testnet)

```bash
TRON_PRIVATE_KEY=<key> node scripts/test-tron-nile-e2e.js
# 19 tests: address computation, ERC20/native sweep, admin, pause, fee, edge cases
```

### TRON E2E (Local TRE — Legacy)

```bash
# Only works with old TRON-specific contracts (pre-unification)
# TRE 4.7.3 does not support Cancun features
node scripts/test-tron-e2e.js
```

## Gas Estimates (EVM)

| Operation | Gas (approximate) |
|-----------|-------------------|
| createProject | ~350,000 |
| batchSweep (1 ERC20 wallet) | ~120,000 |
| batchSweep (10 ERC20 wallets) | ~600,000 |
| setMainWallet | ~30,000 |
| pause / unpause | ~30,000 |
| emergencyWithdraw (ERC20) | ~60,000 |
