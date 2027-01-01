// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../contracts/AniReceipt.sol";

contract AniReceiptSymbolicTest is Test {
    AniReceipt public aniReceipt;
    address public admin = address(0x1);
    address public warehouse = address(0x2);
    address public auditor = address(0x3);
    address public farmer = address(0x4);
    address public verifiedBank = address(0x5);

    function setUp() public {
        vm.startPrank(admin);
        aniReceipt = new AniReceipt(admin);
        aniReceipt.grantRole(aniReceipt.WAREHOUSE_OPERATOR_ROLE(), warehouse);
        aniReceipt.grantRole(aniReceipt.AUDITOR_ROLE(), auditor);
        aniReceipt.setCoopVerification("CDA-ISABELA-001", true);
        aniReceipt.setLenderVerification(verifiedBank, true);
        vm.stopPrank();
    }

    /// @notice Proof 1: Unverified lender escrow addresses can NEVER lock collateral
    function check_onlyVerifiedLendersCanAcceptPledge(
        address arbitraryEscrow,
        uint256 weightKg,
        uint256 moisture
    ) public {
        vm.assume(weightKg > 0 && weightKg < 1_000_000);
        vm.assume(moisture <= 10000);
        vm.assume(!aniReceipt.verifiedLenders(arbitraryEscrow));

        vm.prank(warehouse);
        uint256 id = aniReceipt.mintReceipt(
            AniReceipt.CommodityType.PALAY_RICE,
            weightKg,
            moisture,
            "Cauayan Warehouse 1",
            "CDA-ISABELA-001",
            "PCIC-R02-2026-001",
            keccak256("cert"),
            farmer
        );

        vm.prank(farmer);
        (bool ok, ) = address(aniReceipt).call(abi.encodeCall(aniReceipt.pledgeCollateral, (id, arbitraryEscrow)));
        assert(!ok);
    }

    /// @notice Proof 2: Pledged collateral flagged as IMPAIRED can still be settled by the lender
    function check_impairedCollateralCanStillSettle(
        uint256 weightKg,
        uint256 moisture,
        uint256 payoutAmount
    ) public {
        vm.assume(weightKg > 0 && weightKg < 1_000_000);
        vm.assume(moisture <= 10000);

        vm.prank(warehouse);
        uint256 id = aniReceipt.mintReceipt(
            AniReceipt.CommodityType.YELLOW_CORN,
            weightKg,
            moisture,
            "Ilagan Silo B",
            "CDA-ISABELA-001",
            "PCIC-R02-2026-002",
            keccak256("cert"),
            farmer
        );

        vm.prank(farmer);
        aniReceipt.pledgeCollateral(id, verifiedBank);

        vm.prank(auditor);
        aniReceipt.flagCalamityImpairment(id, "Typhoon flooding");

        vm.prank(verifiedBank);
        aniReceipt.settleLoan(id, farmer, payoutAmount);

        assertEq(aniReceipt.balanceOf(farmer, id), 1);
    }

    /// @notice Proof 3: Post-drying updates can never inflate weight or exceed moisture limits
    function check_postDryingCannotInflateWeight(
        uint256 initialWeight,
        uint256 updatedWeight,
        uint256 updatedMoisture
    ) public {
        vm.assume(initialWeight > 0 && initialWeight < 1_000_000);
        vm.assume(updatedWeight > initialWeight || updatedWeight == 0 || updatedMoisture > 10000);

        vm.prank(warehouse);
        uint256 id = aniReceipt.mintReceipt(
            AniReceipt.CommodityType.WHITE_CORN,
            initialWeight,
            2400,
            "Roxas Dryer 2",
            "CDA-ISABELA-001",
            "PCIC-R02-2026-003",
            keccak256("cert"),
            farmer
        );

        vm.prank(warehouse);
        (bool ok, ) = address(aniReceipt).call(abi.encodeCall(aniReceipt.updatePostDryingMetrics, (id, updatedWeight, updatedMoisture)));
        assert(!ok);
    }
}
