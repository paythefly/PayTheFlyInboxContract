# PayTheFly Inbox

Cross-chain smart contract system for automated token collection (sweep). Generates deterministic wallet addresses via CREATE2 — users deposit to pre-computed addresses, operators batch-sweep to a main wallet in one transaction.

Deployed on Ethereum, BSC, and TRON with 99% shared code.

## Architecture

```
Factory (UUPS Proxy)
  └─ createProject() → Project (BeaconProxy, per merchant)
                          ├─ computeWalletAddress(userId, serialNo)
                          ├─ batchSweep(salts[], token, maxFeeRate)
                          └─ CREATE2 → UniversalSweeper (ephemeral, self-destructs)
```

## Key Features

- **Deterministic addresses** — Compute deposit addresses off-chain, no deployment needed
- **Batch sweep** — Collect from up to 2000 wallets in one transaction
- **Address reuse** — Same address works for repeated deposits (sweeper self-destructs after each sweep)
- **ERC20 + Native** — Supports any ERC20 token and native currency (ETH/BNB/TRX)
- **Fee mechanism** — Configurable platform fee (0-10%) with front-running protection
- **Upgradeable** — Factory (UUPS) and all Projects (Beacon) upgradeable independently
- **Cross-chain** — Same Factory address on all EVM chains; TRON supported with one-line override
- **Anti-squatting** — Project salt bound to creator address, preventing cross-chain ID theft

## Contracts

```
contracts/
├── PayTheFlyInboxFactory.sol         # Project creation, fee config, upgrades
├── PayTheFlyInboxProject.sol         # Wallet computation, sweep, admin
├── UniversalSweeper.sol              # Ephemeral sweeper (104 bytes, pure assembly)
├── tron/
│   └── PayTheFlyInboxProjectTron.sol # TRON override: CREATE2 prefix 0x41
├── interfaces/
├── libraries/
└── mock/
```

## Deployed Addresses

### EVM (Deterministic — same on all chains)

| Chain | Factory |
|-------|---------|
| ETH Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` |
| BSC Mainnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` |
| BSC Testnet | `0xd45F48794DD9f822D95ca0c3a417FfF22A666666` |

### TRON

| Network | Factory |
|---------|---------|
| Mainnet | `TX6TM8T9ABNn6YEwV23CWRQnKDERfgUyeW` |
| Nile | `TJsC2TfAX1s5WAJaw9txsvb1EcbkN7fGLz` |

## Quick Start

```bash
# Install
npm install

# Compile
npx hardhat compile

# Test (EVM)
npx hardhat test    # 49 tests

# Test (TRON Nile)
TRON_PRIVATE_KEY=<key> node scripts/test-tron-nile-e2e.js    # 19 tests

# Deploy (EVM)
npx hardhat run scripts/deploy/deployFactoryDeterministic.js --network bsc

# Deploy (TRON)
TRON_NETWORK=mainnet TRON_PRIVATE_KEY=<key> node scripts/deploy/deployTron.js
```

## Documentation

- [Project Documentation](docs/PROJECT.md) — Architecture, flow, security
- [API Reference](docs/API.md) — All functions, events, error codes
- [Deployment Guide](docs/DEPLOYMENT.md) — Build, deploy, upgrade, test

## Tech Stack

- Solidity 0.8.28 (viaIR, optimizer 100 runs)
- OpenZeppelin Contracts 5.4.0 (Upgradeable)
- EIP-1153 (Transient Storage), EIP-6780 (SELFDESTRUCT)
- CREATE2, Beacon Proxy, UUPS Proxy

## License

MIT
