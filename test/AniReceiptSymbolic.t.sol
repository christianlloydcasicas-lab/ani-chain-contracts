// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../contracts/AniReceipt.sol";

contract Actor {
    function callContract(address target, bytes calldata data) external returns (bool ok, bytes memory ret) {
        return target.call(data);
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata) external pure returns (bytes4) {
        return this.onERC1155BatchReceived.selector;
    }
}

contract AniReceiptSymbolicTest {
    function check_noDoublePledgeOrRedeemWhileLocked(uint256 weightKg, uint256 moisture) public {
        if (weightKg == 0 || weightKg > 1_000_000) return;
        if (moisture == 0 || moisture > 100) return;

        AniReceipt ani = new AniReceipt(address(this));
        Actor operator = new Actor();
        Actor farmer = new Actor();
        Actor lenderA = new Actor();
        Actor lenderB = new Actor();

        ani.grantRole(ani.WAREHOUSE_OPERATOR_ROLE(), address(operator));
        ani.setCoopVerification("CDA-001", true);

        // 1. Operator mints receipt to farmer
        (bool okMint, bytes memory retMint) = operator.callContract(
            address(ani),
            abi.encodeWithSelector(
                ani.mintReceipt.selector,
                AniReceipt.CommodityType.YELLOW_CORN,
                weightKg,
                moisture,
                "WH-01",
                "CDA-001",
                "PCIC-01",
                bytes32(uint256(1)),
                address(farmer)
            )
        );
        assert(okMint);
        uint256 id = abi.decode(retMint, (uint256));

        // 2. Farmer pledges receipt to Lender A
        (bool okPledge,) = farmer.callContract(
            address(ani),
            abi.encodeWithSelector(ani.pledgeCollateral.selector, id, address(lenderA))
        );
        assert(okPledge);

        // 3. Prove double-pledging to Lender B MUST fail for ANY symbolic weight/moisture
        (bool okDouble,) = lenderA.callContract(
            address(ani),
            abi.encodeWithSelector(ani.pledgeCollateral.selector, id, address(lenderB))
        );
        assert(!okDouble);

        // 4. Prove redeeming while pledged MUST fail
        (bool okRedeem,) = lenderA.callContract(
            address(ani),
            abi.encodeWithSelector(ani.redeemReceipt.selector, id)
        );
        assert(!okRedeem);
    }

    function check_strictRoleSeparation(uint256 weightKg, uint256 moisture) public {
        if (weightKg == 0 || weightKg > 1_000_000) return;
        if (moisture == 0 || moisture > 100) return;

        AniReceipt ani = new AniReceipt(address(this));
        Actor operator = new Actor();
        Actor farmer = new Actor();
        Actor attacker = new Actor();

        ani.grantRole(ani.WAREHOUSE_OPERATOR_ROLE(), address(operator));
        ani.setCoopVerification("CDA-001", true);

        // 1. Unauthorized attacker cannot verify a cooperative
        (bool okVerify,) = attacker.callContract(
            address(ani),
            abi.encodeWithSelector(ani.setCoopVerification.selector, "CDA-FAKE", true)
        );
        assert(!okVerify);

        // 2. Unauthorized attacker cannot mint a receipt for ANY symbolic weight/moisture
        (bool okFakeMint,) = attacker.callContract(
            address(ani),
            abi.encodeWithSelector(
                ani.mintReceipt.selector,
                AniReceipt.CommodityType.PALAY_RICE,
                weightKg,
                moisture,
                "WH-01",
                "CDA-001",
                "PCIC-01",
                bytes32(uint256(2)),
                address(attacker)
            )
        );
        assert(!okFakeMint);

        // 3. Valid operator mints a real receipt
        (bool okMint, bytes memory retMint) = operator.callContract(
            address(ani),
            abi.encodeWithSelector(
                ani.mintReceipt.selector,
                AniReceipt.CommodityType.PALAY_RICE,
                weightKg,
                moisture,
                "WH-01",
                "CDA-001",
                "PCIC-01",
                bytes32(uint256(3)),
                address(farmer)
            )
        );
        assert(okMint);
        uint256 id = abi.decode(retMint, (uint256));

        // 4. Unauthorized attacker cannot flag calamity impairment
        (bool okImpair,) = attacker.callContract(
            address(ani),
            abi.encodeWithSelector(ani.flagCalamityImpairment.selector, id, "Fake flood claim")
        );
        assert(!okImpair);
    }
}
