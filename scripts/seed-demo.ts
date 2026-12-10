import hre from "hardhat";

const CONTRACT_ADDRESS = "0x553c7B49C7F87187D411701E637f3CE7B4997909";

async function main() {
  const { ethers } = await hre.network.connect();
  const [admin] = await ethers.getSigners();
  const adminAddr = await admin.getAddress();
  const ani = await ethers.getContractAt("AniReceipt", CONTRACT_ADDRESS, admin);

  console.log("1. Approving cooperative CDA-ISABELA-001...");
  await (await ani.setCoopVerification("CDA-ISABELA-001", true)).wait();

  console.log("2. Minting Receipt #1 (Yellow Corn - MINTED)...");
  await (await ani.mintReceipt(0, 5000, 14, "WH-CAUAYAN-01", "CDA-ISABELA-001", "PCIC-R02-2026-001", ethers.id("SCALE-TICKET-101"), adminAddr)).wait();

  console.log("3. Minting & Pledging Receipt #2 (Palay Rice - PLEDGED AS COLLATERAL)...");
  await (await ani.mintReceipt(2, 3200, 13, "WH-ILAGAN-02", "CDA-ISABELA-001", "PCIC-R02-2026-002", ethers.id("SCALE-TICKET-102"), adminAddr)).wait();
  await (await ani.pledgeCollateral(2, "0x000000000000000000000000000000000000dEaD")).wait();

  console.log("4. Minting Receipt #3 (White Corn - MINTED)...");
  await (await ani.mintReceipt(1, 4150, 14, "WH-SANTIAGO-03", "CDA-ISABELA-001", "PCIC-R02-2026-003", ethers.id("SCALE-TICKET-103"), adminAddr)).wait();

  console.log("5. Revoking operational roles from Admin for strict least-privilege...");
  await (await ani.revokeRole(await ani.WAREHOUSE_OPERATOR_ROLE(), adminAddr)).wait();
  await (await ani.revokeRole(await ani.AUDITOR_ROLE(), adminAddr)).wait();

  console.log("✅ Seeded Receipts #1, #2, and #3 on Base Sepolia & enforced least-privilege!");
}

main().catch((err) => { console.error(err); process.exitCode = 1; });
