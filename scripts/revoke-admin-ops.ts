import hre from "hardhat";

const CONTRACT_ADDRESS = "0x112a7D6812bD10D0ABd1BC9E060DDdB997872eA8";

async function main() {
  const { ethers } = await hre.network.connect();
  const [admin] = await ethers.getSigners();
  const adminAddr = await admin.getAddress();

  const aniReceipt = await ethers.getContractAt("AniReceipt", CONTRACT_ADDRESS, admin);

  const WAREHOUSE_ROLE = await aniReceipt.WAREHOUSE_OPERATOR_ROLE();
  const AUDITOR_ROLE = await aniReceipt.AUDITOR_ROLE();

  console.log("Revoking WAREHOUSE_OPERATOR_ROLE from Admin...");
  await (await aniReceipt.revokeRole(WAREHOUSE_ROLE, adminAddr)).wait();

  console.log("Revoking AUDITOR_ROLE from Admin...");
  await (await aniReceipt.revokeRole(AUDITOR_ROLE, adminAddr)).wait();

  console.log("✅ Admin operational roles revoked!");
  console.log("Admin has WAREHOUSE_ROLE:", await aniReceipt.hasRole(WAREHOUSE_ROLE, adminAddr));
  console.log("Admin has AUDITOR_ROLE:  ", await aniReceipt.hasRole(AUDITOR_ROLE, adminAddr));
}

main().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
