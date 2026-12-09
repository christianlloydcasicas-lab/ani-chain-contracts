import hre from "hardhat";

const CONTRACT_ADDRESS = "0x112a7D6812bD10D0ABd1BC9E060DDdB997872eA8";
const COOP_ID = "CDA-ISABELA-001";

async function main() {
  const { ethers } = await hre.network.connect();
  const [admin] = await ethers.getSigners();
  const walletAddr = await admin.getAddress();

  console.log("Running lifecycle test with wallet:", walletAddr);

  const aniReceipt = await ethers.getContractAt("AniReceipt", CONTRACT_ADDRESS, admin);

  // 1. Verify Cooperative (DEFAULT_ADMIN_ROLE)
  const isVerified = await aniReceipt.verifiedCoops(COOP_ID);
  if (!isVerified) {
    console.log(`1. Verifying cooperative ${COOP_ID}...`);
    const tx = await aniReceipt.setCoopVerification(COOP_ID, true);
    await tx.wait();
  } else {
    console.log(`1. Cooperative ${COOP_ID} already verified.`);
  }

  // 2. Mint Warehouse Receipt (WAREHOUSE_OPERATOR_ROLE)
  console.log("2. Minting warehouse receipt...");
  const qualityCertHash = ethers.id("BPI-NFA-GRADE-A-CERT-2026");
  const mintTx = await aniReceipt.mintReceipt(
    0, // CommodityType.YELLOW_CORN
    5000, // 5,000 kg net weight
    18, // 18% initial moisture
    "Cauayan City Warehouse #2, Isabela",
    COOP_ID,
    "PCIC-R02-2026-88412",
    qualityCertHash,
    walletAddr // Depositor (farmer)
  );
  const mintReceipt = await mintTx.wait();

  // Parse ReceiptMinted event to get exact receiptId
  const mintedEvent = mintReceipt?.logs
    .map((log) => {
      try {
        return aniReceipt.interface.parseLog(log);
      } catch {
        return null;
      }
    })
    .find((parsed) => parsed?.name === "ReceiptMinted");

  const receiptId = mintedEvent?.args.receiptId ?? 1n;
  console.log(`   Minted Receipt ID: ${receiptId.toString()}`);

  // 3. Update Post-Drying Metrics (WAREHOUSE_OPERATOR_ROLE)
  console.log("3. Updating post-drying weight (4,750 kg) and moisture (13%)...");
  const dryTx = await aniReceipt.updatePostDryingMetrics(receiptId, 4750, 13);
  await dryTx.wait();

  // 4. Pledge Collateral (Token Holder)
  console.log("4. Pledging receipt as loan collateral...");
  const pledgeTx = await aniReceipt.pledgeCollateral(receiptId, walletAddr);
  await pledgeTx.wait();

  // 5. Settle Loan (Lender Escrow)
  console.log("5. Settling loan and returning receipt...");
  const settleTx = await aniReceipt.settleLoan(receiptId, walletAddr, 150000);
  await settleTx.wait();

  // 6. Redeem Physical Grain & Burn Token (Token Holder)
  console.log("6. Redeeming grain and burning ERC-1155 token...");
  const redeemTx = await aniReceipt.redeemReceipt(receiptId);
  await redeemTx.wait();

  const finalData = await aniReceipt.receipts(receiptId);
  console.log("✅ Lifecycle complete! Final status enum (4 = REDEEMED):", Number(finalData.status));
}

main().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
