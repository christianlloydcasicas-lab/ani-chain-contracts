import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

const AniReceiptModule = buildModule("AniReceiptModule", (m) => {
  const initialOwner = m.getAccount(0);

  const aniReceipt = m.contract("AniReceipt", [initialOwner]);

  return { aniReceipt };
});

export default AniReceiptModule;
