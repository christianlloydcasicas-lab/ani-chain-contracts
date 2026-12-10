import hre from "hardhat";

const CONTRACT_ADDRESS = "0x553c7B49C7F87187D411701E637f3CE7B4997909";
const WAREHOUSE_ADDRESS = "0x7a3DA88ef7D43D4628442873C6364D9Cf58735ac";
const AUDITOR_ADDRESS = "0x4917C641d41A57B3F82DEf6a4db0e77729974B61";

// Set to true ONLY after confirming your new wallets work and have gas
const REVOKE_OPERATIONAL_ROLES_FROM_ADMIN = true;

async function main() {
  const { ethers } = await hre.network.connect();
  const [admin] = await ethers.getSigners();
  const adminAddr = await admin.getAddress();

  const aniReceipt = await ethers.getContractAt("AniReceipt", CONTRACT_ADDRESS, admin);

  const WAREHOUSE_ROLE = await aniReceipt.WAREHOUSE_OPERATOR_ROLE();
  const AUDITOR_ROLE = await aniReceipt.AUDITOR_ROLE();

  // 1. Grant WAREHOUSE_OPERATOR_ROLE
  console.log(`Granting WAREHOUSE_OPERATOR_ROLE to ${WAREHOUSE_ADDRESS}...`);
  const tx1 = await aniReceipt.grantRole(WAREHOUSE_ROLE, WAREHOUSE_ADDRESS);
  await tx1.wait();

  // 2. Grant AUDITOR_ROLE
  console.log(`Granting AUDITOR_ROLE to ${AUDITOR_ADDRESS}...`);
  const tx2 = await aniReceipt.grantRole(AUDITOR_ROLE, AUDITOR_ADDRESS);
  await tx2.wait();

  // 3. Send 0.002 Base Sepolia ETH to each wallet for gas
  console.log("Sending 0.002 ETH gas stipend to Warehouse Operator...");
  const fund1 = await admin.sendTransaction({
    to: WAREHOUSE_ADDRESS,
    value: ethers.parseEther("0.002"),
  });
  await fund1.wait();

  console.log("Sending 0.002 ETH gas stipend to Auditor...");
  const fund2 = await admin.sendTransaction({
    to: AUDITOR_ADDRESS,
    value: ethers.parseEther("0.002"),
  });
  await fund2.wait();

  // 4. Optional: Revoke operational roles from Admin for strict least-privilege
  if (REVOKE_OPERATIONAL_ROLES_FROM_ADMIN) {
    console.log("Revoking WAREHOUSE_OPERATOR_ROLE and AUDITOR_ROLE from Admin...");
    await (await aniReceipt.revokeRole(WAREHOUSE_ROLE, adminAddr)).wait();
    await (await aniReceipt.revokeRole(AUDITOR_ROLE, adminAddr)).wait();
  }

  console.log("✅ Role separation complete!");
  console.log("Warehouse hasRole:", await aniReceipt.hasRole(WAREHOUSE_ROLE, WAREHOUSE_ADDRESS));
  console.log("Auditor hasRole:  ", await aniReceipt.hasRole(AUDITOR_ROLE, AUDITOR_ADDRESS));
}

main().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
