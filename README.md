# Ani Chain — Smart Contracts (`ani-chain-contracts`)

**Ani Chain** is an on-chain agricultural warehouse receipt protocol built on **Base** for grain cooperatives, rural banks, and crop insurers in Cagayan Valley (Region II, Isabela), Philippines. Using the **ERC-1155** standard and role-based access control, `AniReceipt.sol` tokenizes physical harvests (Yellow Corn, White Corn, and Palay Rice) into verifiable, non-double-pledgeable digital collateral.

---

## Live Deployment (Base Sepolia Testnet)

| Property | Value |
| :--- | :--- |
| **Network** | Base Sepolia (`Chain ID: 84532`) |
| **Contract Name** | `AniReceipt` (`ERC1155`, `AccessControl`) |
| **Contract Address** | [`0x112a7D6812bD10D0ABd1BC9E060DDdB997872eA8`](https://basescan.org) |
| **Block Explorer** | [Base Sepolia Basescan](https://basescan.org) |
| **Companion Web App** | [https://vercel.app](https://vercel.app) |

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
BASE_SEPOLIA_RPC_URL=https://base.org
DEPLOYER_PRIVATE_KEY=0xYOUR_TESTNET_PRIVATE_KEY
```

Run the deployment script:
```bash
npx hardhat run scripts/deploy.js --network baseSepolia
```

---

## License
MIT
