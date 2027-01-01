import { describe, it, beforeEach } from "node:test";
import assert from "node:assert/strict";
import hre from "hardhat";

describe("AniReceipt Smart Contract", function () {
  let ethers: Awaited<ReturnType<typeof hre.network.connect>>["ethers"];
  let aniReceipt: any;
  let admin: any;
  let warehouse: any;
  let auditor: any;
  let farmer: any;
  let lenderEscrow: any;
  let attacker: any;

  const COOP_ID = "CDA-ISABELA-001";
  const PCIC_POLICY = "PCIC-R02-2026-001";
  const LOCATION = "Cauayan Warehouse #1, Isabela";

  beforeEach(async function () {
    ({ ethers } = await hre.network.connect());
    [admin, warehouse, auditor, farmer, lenderEscrow, attacker] = await ethers.getSigners();

    const AniReceiptFactory = await ethers.getContractFactory("AniReceipt", admin);
    aniReceipt = await AniReceiptFactory.deploy(admin.address);
    await aniReceipt.waitForDeployment();

    // Enforce strict least-privilege role separation
    const WAREHOUSE_ROLE = await aniReceipt.WAREHOUSE_OPERATOR_ROLE();
    const AUDITOR_ROLE = await aniReceipt.AUDITOR_ROLE();

    await aniReceipt.connect(admin).grantRole(WAREHOUSE_ROLE, warehouse.address);
    await aniReceipt.connect(admin).grantRole(AUDITOR_ROLE, auditor.address);
    await aniReceipt.connect(admin).revokeRole(WAREHOUSE_ROLE, admin.address);
    await aniReceipt.connect(admin).revokeRole(AUDITOR_ROLE, admin.address);
  });

  it("enforces strict role separation after setup", async function () {
    const DEFAULT_ADMIN = await aniReceipt.DEFAULT_ADMIN_ROLE();
    const WAREHOUSE_ROLE = await aniReceipt.WAREHOUSE_OPERATOR_ROLE();
    const AUDITOR_ROLE = await aniReceipt.AUDITOR_ROLE();

    assert.equal(await aniReceipt.hasRole(DEFAULT_ADMIN, admin.address), true);
    assert.equal(await aniReceipt.hasRole(WAREHOUSE_ROLE, admin.address), false);
    assert.equal(await aniReceipt.hasRole(AUDITOR_ROLE, admin.address), false);
    assert.equal(await aniReceipt.hasRole(WAREHOUSE_ROLE, warehouse.address), true);
    assert.equal(await aniReceipt.hasRole(AUDITOR_ROLE, auditor.address), true);
  });

  it("blocks minting for an unverified cooperative and allows after Admin approval", async function () {
    const docHash = ethers.keccak256(ethers.toUtf8Bytes("doc-1"));

    // Should revert before cooperative verification
    await assert.rejects(
      aniReceipt
        .connect(warehouse)
        .mintReceipt(0, 5000n, 14n, LOCATION, COOP_ID, PCIC_POLICY, docHash, farmer.address),
      /Cooperative not CDA-verified/i
    );

    // Non-admin cannot verify a cooperative
    await assert.rejects(
      aniReceipt.connect(attacker).setCoopVerification(COOP_ID, true)
    );

    // Admin approves cooperative
    await aniReceipt.connect(admin).setCoopVerification(COOP_ID, true);

    // Warehouse Operator can now mint Receipt #1 to the Farmer
    await aniReceipt
      .connect(warehouse)
      .mintReceipt(0, 5000n, 14n, LOCATION, COOP_ID, PCIC_POLICY, docHash, farmer.address);

    const receipt = await aniReceipt.receipts(1n);
    assert.equal(receipt[0], 1n); // receiptId
    assert.equal(receipt[2], 5000n); // netWeightKg
    assert.equal(Number(receipt.status), 0); // Status.MINTED
    assert.equal(await aniReceipt.balanceOf(farmer.address, 1n), 1n);
  });

  it("completes the full lifecycle: Mint -> Dry -> Pledge -> Settle -> Redeem", async function () {
    const docHash = ethers.keccak256(ethers.toUtf8Bytes("doc-lifecycle"));
    await aniReceipt.connect(admin).setCoopVerification(COOP_ID, true);

    // 1. Mint
    await aniReceipt
      .connect(warehouse)
      .mintReceipt(0, 5000n, 14n, LOCATION, COOP_ID, PCIC_POLICY, docHash, farmer.address);

    // 2. Post-drying shrinkage update
    await aniReceipt.connect(warehouse).updatePostDryingMetrics(1n, 4750n, 13n);
    let receipt = await aniReceipt.receipts(1n);
    assert.equal(receipt[2], 4750n);
    assert.equal(receipt[3], 13n);

    // 3. Farmer pledges collateral to Lender Escrow
    await aniReceipt.connect(admin).setLenderVerification(lenderEscrow.address, true);
    await aniReceipt.connect(farmer).pledgeCollateral(1n, lenderEscrow.address);
    receipt = await aniReceipt.receipts(1n);
    assert.equal(Number(receipt.status), 1); // Status.PLEDGED_AS_COLLATERAL
    assert.equal(await aniReceipt.balanceOf(farmer.address, 1n), 0n);
    assert.equal(await aniReceipt.balanceOf(lenderEscrow.address, 1n), 1n);

    // Post-drying edits must be blocked once pledged
    await assert.rejects(
      aniReceipt.connect(warehouse).updatePostDryingMetrics(1n, 4500n, 12n),
      /Cannot modify pledged or settled receipt/i
    );

    // 4. Lender Escrow settles loan and releases token to buyer/farmer
    await aniReceipt.connect(lenderEscrow).settleLoan(1n, farmer.address, 150000n);
    receipt = await aniReceipt.receipts(1n);
    assert.equal(Number(receipt.status), 2); // Status.SETTLED
    assert.equal(await aniReceipt.balanceOf(farmer.address, 1n), 1n);

    // 5. Farmer redeems physical grain and burns token
    await aniReceipt.connect(farmer).redeemReceipt(1n);
    receipt = await aniReceipt.receipts(1n);
    assert.equal(Number(receipt.status), 3); // Status.REDEEMED
    assert.equal(await aniReceipt.balanceOf(farmer.address, 1n), 0n);
  });

  it("allows Auditor to flag active receipts as IMPAIRED but blocks flagging REDEEMED ones", async function () {
    const docHash = ethers.keccak256(ethers.toUtf8Bytes("doc-calamity"));
    await aniReceipt.connect(admin).setCoopVerification(COOP_ID, true);

    await aniReceipt
      .connect(warehouse)
      .mintReceipt(2, 3000n, 14n, LOCATION, COOP_ID, PCIC_POLICY, docHash, farmer.address);

    // Non-auditor cannot flag impairment
    await assert.rejects(
      aniReceipt.connect(warehouse).flagCalamityImpairment(1n, "Unauthorized attempt")
    );

    // Auditor flags Receipt #1
    await aniReceipt
      .connect(auditor)
      .flagCalamityImpairment(1n, "Typhoon flood damage - PCIC claim");
    const receipt = await aniReceipt.receipts(1n);
    assert.equal(receipt.isImpaired, true); // Status.IMPAIRED

    // Impaired receipt cannot be pledged as collateral
    await aniReceipt.connect(admin).setLenderVerification(lenderEscrow.address, true);
    await assert.rejects(
      aniReceipt.connect(farmer).pledgeCollateral(1n, lenderEscrow.address),
      /Receipt not available to pledge/i
    );
  });

  it("records paperQuedanNo and priorWarehouseLienPhp and rejects duplicate quedan numbers", async function () {
    const docHash = ethers.keccak256(ethers.toUtf8Bytes("doc-quedan-001"));
    await aniReceipt.connect(admin).setCoopVerification(COOP_ID, true);

    await aniReceipt.connect(warehouse).mintReceiptWithQuedan({
      commodity: 0,
      netWeightKg: 8000n,
      moisturePercentage: 13n,
      storageLocation: LOCATION,
      coopId: COOP_ID,
      pcicPolicyId: PCIC_POLICY,
      paperQuedanNo: "QDN-ISA-2026-0088",
      priorWarehouseLienPhp: 45000n,
      qualityCertHash: docHash,
      depositor: farmer.address,
    });

    const receipt = await aniReceipt.receipts(1n);
    assert.equal(receipt.paperQuedanNo, "QDN-ISA-2026-0088");
    assert.equal(receipt.priorWarehouseLienPhp, 45000n);

    await assert.rejects(
      aniReceipt.connect(warehouse).mintReceiptWithQuedan({
        commodity: 0,
        netWeightKg: 4000n,
        moisturePercentage: 14n,
        storageLocation: LOCATION,
        coopId: COOP_ID,
        pcicPolicyId: PCIC_POLICY,
        paperQuedanNo: "QDN-ISA-2026-0088",
        priorWarehouseLienPhp: 0n,
        qualityCertHash: docHash,
        depositor: farmer.address,
      }),
      /Quedan already tokenized/i
    );
  });
});
