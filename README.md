# Aave V4

A unified liquidity layer and modular architecture that enhances capital efficiency, scalability, and risk management.

## Table of Contents

- [Documentation](#documentation)
- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Dependencies](#dependencies)
- [Development](#development)
- [Security](#security)

## Documentation

- [Aave V4 Docs](https://aave.com/docs/aave-v4)
- [Aave V4 Overview](./docs/overview.md)
- [Liquidation Engine](./docs/features/LiquidationEngine.md)
- [Reinvestment Model](./docs/features/ReinvestmentModule.md)
- [Siloed Borrowing](./docs/features/SiloedBorrowing.md)
- [Isolation Mode](./docs/features/IsolationMode.md)
- [Efficiency Mode](./docs/features/EfficiencyMode.md)
- [Dynamic Configuration](./docs/features/DynamicConfiguration.md)
- [Position Manager](./docs/features/PositionManager.md)
- [Tokenization Spoke](./docs/features/TokenizationSpoke.md)

## Architecture

The Aave V4 architecture follows a modular **hub-and-spoke design** that separates liquidity management from user-facing operations and collateralization.

## Repository Structure

```
aave-v4/
├── src/                          # Main source code
│   ├── access/                   # Access control contracts
│   ├── config-engine/            # Config engine for governance payload generation
│   ├── dependencies/             # Dependencies (Chainlink, OpenZeppelin, etc.)
│   ├── deployments/              # Deployment framework
│   ├── hub/                      # Hub contracts and interfaces
│   ├── interfaces/               # Shared interfaces
│   ├── libraries/                # Shared libraries (math, types)
│   ├── position-manager/         # Position Managers, including gateway contracts
│   ├── spoke/                    # Spoke contracts and interfaces
│   └── utils/                    # Utility contracts (Multicall, etc.)
├── tests/                        # Test suite
│   ├── config-engine/            # Config engine tests
│   ├── contracts/                # Contract tests (hub, spoke, tokenization, etc.)
│   ├── deployments/              # Deployment tests
│   ├── gas/                      # Gas snapshot tests
│   ├── helpers/                  # Test helpers and mocks
│   ├── misc/                     # Symbolic tests, prototype development
│   ├── scripts/                  # Script tests
│   ├── setup/                    # Base test setup and fixtures
│   └── utils/                    # Test utilities
├── scripts/                      # Deployment scripts
│   ├── deploy/                   # Deploy scripts (batch base, chain-specific, examples)
│   └── utils/                    # Script utilities
├── output/                       # Deployment output and reports
├── resources/                    # Static resources (diagrams, etc.)
├── snapshots/                    # Gas snapshots
└── lib/                          # Foundry dependencies
```

## Dependencies

### Required

- **[Foundry](https://book.getfoundry.sh/getting-started/installation)** - Development framework
  ```bash
  curl -L https://foundry.paradigm.xyz | bash
  foundryup  # Update to latest version
  ```
- **[Node.js](https://nodejs.org/en/download)** - For linting and tooling

  ```bash
  # Verify installation
  node --version
  yarn --version
  # Install dependencies
  yarn install
  ```

### Optional

- **Lcov** - For coverage reports

  ```bash
  # Ubuntu
  sudo apt install lcov

  # macOS
  brew install lcov
  ```

### Dependency Strategy

Dependencies are located in the `src/dependencies` subfolder rather than managed through external package managers. This approach:

- Mitigates supply chain attack vectors
- Ensures dependency immutability
- Minimizes installation overhead
- Provides simplified version control and auditability

## Quickstart

### 1. Clone the Repository

```bash
git clone https://github.com/aave/aave-v4.git
cd aave-v4
```

### 2. Install Dependencies

```bash
# Copy environment template and populate
cp .env.example .env

# Install Foundry dependencies
forge install

# Install Node.js dependencies (required for linting)
yarn install
```

### 3. Build Contracts

```bash
forge build
```

## Development

### Testing

- **Run full test suite**: `make test` or `forge test -vvv`
- **Run specific test file**: `forge test --match-contract ...`
- **Run with gas reporting**: `make gas-report`
- **Generate coverage report**: `make coverage`

### Code Quality

- **Check contract sizes**: `forge build --sizes`
- **Check linting**: `yarn lint`
- **Fix linting issues**: `yarn lint:fix`
- **Generate Rust bindings**: `yarn rs:generate`

### Gas Snapshots

Gas snapshots are automatically generated and stored in the `snapshots/` directory. To update snapshots:

```bash
make gas-report
```

Snapshot files generated:

- `Hub.Operations.json`: Gas for Hub actions or treasury operations invoked by Spokes.
- `Spoke.Operations.json`: Gas for user-facing Spoke operations.
- `Spoke.Operations.ZeroRiskPremium.json`: Same scenarios as `Spoke.Operations.json` but with Collateral Risk set to 0, to show baseline gas excluding risk-premium computation.
- `Spoke.Getters.json`: Gas for getters across different combinations of supplies/borrows.
- `NativeTokenGateway.Operations.json`: Gas for native-asset (ETH) gateway flows.
- `SignatureGateway.Operations.json`: Gas for EIP-712 meta-transactions.

## Security

### Audit Reports

You can find all audit reports under [audits](./audits/):

- [2025-10-20 - Aave V4 - Blackthorn](./audits/2025-10-20_Aave-V4_Blackthorn.pdf)
- [2025-11-06 - Aave V4 - TrailOfBits](./audits/2025-11-06_Aave-V4_TrailOfBits.pdf)
- [2026-01-27 - Aave V4 - Certora](./audits/2026-01-27_Aave-V4_Certora.pdf)
- [2026-01-28 - Aave V4 - ChainSecurity](./audits/2026-01-28_Aave-V4_ChainSecurity.pdf)
- [2026-02-10 - TokenizationSpoke - ChainSecurity](./audits/2026-02-10_TokenizationSpoke_ChainSecurity.pdf)
- [2026-02-24 - Aave V4 - Blackthorn](./audits/2026-02-24_Aave-V4_Blackthorn.pdf)
- [2026-03-09 - Aave V4 - Certora](./audits/2026-03-09_Aave-V4_Certora.pdf)
- [2026-03-09 - Hub Formal Verification - Certora](./audits/2026-03-09_Hub-Formal-Verification_Certora.pdf)
- [2026-03-09 - Libraries Formal Verification - Certora](./audits/2026-03-09_Libraries-Formal-Verification_Certora.pdf)
- [2026-03-09 - Spoke Formal Verification - Certora](./audits/2026-03-09_Spoke-Formal-Verification_Certora.pdf)
- [2026-03-13 - TokenizationSpoke - Certora](./audits/2026-03-13_TokenizationSpoke_Certora.pdf)
- [2026-03-23 - Aave V4 - ChainSecurity](./audits/2026-03-23_Aave-V4_ChainSecurity.pdf)
- [2026-04-06 - PositionManagers - Certora](./audits/2026-04-06_PositionManagers_Certora.pdf)
- [2026-04-13 - TokenizationSpoke Formal Verification - Certora](./audits/2026-04-13_TokenizationSpoke-Formal-Verification_Certora.pdf)
- [2026-11-02 - Config and Deploy Engine - Certora](./audits/2026-11-02_Config-and-Deploy-Engine_Certora.pdf)

### Bug Bounty

Aave V4 has an active bug bounty program on [Sherlock](https://audits.sherlock.xyz/bug-bounties/300).

# License

Aave V4 is licensed under the Business Source License, see [LICENSE](./LICENSE). Each Solidity file in Aave V4 states the applicable license. As a customized license, BUSL uses the `LicenseRef-` prefix per [SPDX Spec v2.3, Annex E](https://spdx.github.io/spdx-spec/v2.3/using-SPDX-short-identifiers-in-source-files/).

# Contributing

Contributions are licensed under the Aave Protocol Contributor License Agreement, see [CLA_LICENSE](./CLA_LICENSE). See [CONTRIBUTING](./CONTRIBUTING.md) for further details and guidelines.
