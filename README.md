# Ani Chain — Smart Contracts (`ani-chain-contracts`)

**Ani Chain** is an on-chain agricultural warehouse receipt protocol built on **Base** for grain cooperatives, rural banks, and crop insurers in Cagayan Valley (Region II, Isabela), Philippines. Using the **ERC-1155** standard and role-based access control, `AniReceipt.sol` tokenizes physical harvests (Yellow Corn, White Corn, and Palay Rice) into verifiable, non-double-pledgeable digital collateral.

---

## Protocol Litepaper (v1.0)

- **Download PDF (GitHub):** [AniChain Protocol Litepaper v1.0](./docs/AniChain_Protocol_Litepaper_v1.pdf)
- **Live Web Mirror:** [ani-chain-web.vercel.app/AniChain_Protocol_Litepaper_v1.pdf](https://vercel.app)
- **Scope:** ERC-1155 Digital Quedan state machine, anti-double-pledging transfer locks, Philippine statutory alignment (Act No. 2137 & RA 11057 PPSA), Halmos & Slither formal verification, and 2026–2028 PSA-anchored regional rollout.

## Live Deployment (Base Sepolia Testnet)

| Property | Value |
| :--- | :--- |
| **Network** | Base Sepolia (`Chain ID: 84532`) |
| **Contract Name** | `AniReceipt` (`ERC1155`, `AccessControl`) |
| **Contract Address** | [`0x6ff69fbB5AC3bDC36aB236c3A6ae75557d95EB74`](https://base-sepolia.blockscout.com) |
| **Block Explorer** | [Base Sepolia Blockscout](https://base-sepolia.blockscout.com) |
| **Companion Web App** | [https://ani-chain-web.vercel.app](https://ani-chain-web.vercel.app) |

---

## Protocol Architecture & Lifecycle

`AniReceipt` enforces strict separation of duties across agricultural supply chain and credit stakeholders:

1. **Cooperative Verification (`DEFAULT_ADMIN_ROLE`)**
   * Only Cooperative Development Authority (CDA)-verified cooperatives can have receipts minted under their registration ID (`setCoopVerification`).
2. **Warehouse Intake & Minting (`WAREHOUSE_OPERATOR_ROLE`)**
   * Accredited warehouses record commodity type (`Yellow Corn`, `White Corn`, `Palay Rice`), initial net weight (`kg`), moisture percentage, warehouse location, cooperative ID, and PCIC insurance policy reference (`mintReceipt`), minting ERC-1155 Token `#id` to the depositor.
3. **Post-Drying Shrinkage Adjustment (`WAREHOUSE_OPERATOR_ROLE`)**
   * Operators update verified dry weight and moisture levels (`updatePostDryingMetrics`) before credit underwriting.
4. **Collateral Pledge & Loan Settlement (`Receipt Holder` / `Lender Escrow`)**
   * Farmers/cooperatives lock the receipt as loan collateral (`pledgeCollateral`), preventing double-pledging across rural banks. Upon repayment, the lender releases the lien (`settleLoan`), allowing physical grain redemption (`redeemReceipt`).
5. **Calamity Impairment Flagging (`CLAIMS_AUDITOR_ROLE`)**
   * Philippine Crop Insurance Corporation (PCIC) adjusters flag typhoon- or flood-damaged inventory (`flagCalamityImpairment`) to trigger transparent indemnity settlement.

---

## Local Setup & Testing

### Prerequisites
* **Node.js** `v20+` (LTS)
* **npm** `v10+`

### Installation & Compilation
```bash
git clone <your-repo-url>/ani-chain-contracts.git
cd ani-chain-contracts
npm install
npx hardhat compile
```

### Run Automated Test Suite
```bash
npx hardhat test
```

### Deploy to Base Sepolia
Create a `.env` file in the root directory:
```env
BASE_SEPOLIA_RPC_URL=https://sepolia.base.org
DEPLOYER_PRIVATE_KEY=0xYOUR_TESTNET_PRIVATE_KEY
```

Run the deployment script:
```bash
npx hardhat run scripts/deploy.js --network baseSepolia
```

---

## Security & Formal Verification

`AniReceipt.sol` undergoes a 4-layer automated security and mathematical verification pipeline designed to protect rural banks, agricultural cooperatives, and crop insurers against collateral fraud and smart contract exploits:

| Verification Layer | Tool | Coverage & Result | Institutional Risk Mitigated |
| :--- | :--- | :--- | :--- |
| **Static Security Analysis** | **Slither** | **0 findings** across 102 detectors (`21 contracts analyzed`) | Eliminates known Solidity vulnerabilities, reentrancy vectors, and unchecked external calls. |
| **Formal Verification (Symbolic Execution)** | **Halmos** | **2/2 mathematical proofs passed** (`check_noDoublePledgeOrRedeemWhileLocked`, `check_strictRoleSeparation`) | Mathematically proves across all possible grain weights and moisture values that a pledged receipt cannot be double-pledged or redeemed while under bank lien. |
| **Exploit & Stateful Fuzz Testing** | **Foundry (`forge`)** | **3/3 passed** (`256` randomized fuzz runs + single/batch ERC-1155 transfer bypass & malicious receiver reentrancy simulations) | Guarantees ERC-1155 `safeTransferFrom` and `safeBatchTransferFrom` cannot move collateral outside `pledgeCollateral` / `settleLoan`. |
| **Lifecycle Integration Testing** | **Hardhat** | **4/4 end-to-end scenarios passed** | Verifies role separation (`DEFAULT_ADMIN_ROLE`, `WAREHOUSE_OPERATOR_ROLE`, `AUDITOR_ROLE`), post-drying shrinkage updates, loan settlement, and PCIC calamity impairment. |

### Reproduce Verification Locally
```bash
# 1. Static analysis (102 detectors)
slither . --filter-paths "node_modules"

# 2. Formal symbolic execution proofs
halmos --contract AniReceiptSymbolicTest

# 3. Exploit simulations & stateful fuzzing
forge test --match-path test/AniReceiptExploit.t.sol -vvv

# 4. End-to-end lifecycle tests
npx hardhat test
```

## License
MIT
