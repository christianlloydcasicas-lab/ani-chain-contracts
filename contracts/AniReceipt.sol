// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

/**
 * @title AniReceipt
 * @notice Upgraded Tokenized Warehouse Receipt (ERC-1155) for Ani Chain (Isabela, PH)
 */
contract AniReceipt is ERC1155, AccessControl {
    bytes32 public constant WAREHOUSE_OPERATOR_ROLE = keccak256("WAREHOUSE_OPERATOR_ROLE");
    bytes32 public constant AUDITOR_ROLE = keccak256("AUDITOR_ROLE");

    enum Status { MINTED, PLEDGED_AS_COLLATERAL, SETTLED, REDEEMED, IMPAIRED }
    enum CommodityType { YELLOW_CORN, WHITE_CORN, PALAY_RICE }

    struct ReceiptMetadata {
        uint256 receiptId;
        CommodityType commodity;
        uint256 netWeightKg;
        uint256 moisturePercentage;
        string storageLocation;
        string coopId;
        string pcicPolicyId;
        bytes32 qualityCertHash;
        address depositor;
        address lenderEscrow;
        Status status;
        uint256 timestamp;
    }

    uint256 private _nextReceiptId = 1;
    mapping(uint256 => ReceiptMetadata) public receipts;
    mapping(string => bool) public verifiedCoops;

    event CoopVerified(string coopId, bool status);
    event ReceiptMinted(uint256 indexed receiptId, address indexed depositor, string coopId, uint256 netWeightKg);
    event WeightUpdatedAfterDrying(uint256 indexed receiptId, uint256 newWeightKg, uint256 newMoisture);
    event CollateralPledged(uint256 indexed receiptId, address indexed lenderEscrow);
    event LoanSettled(uint256 indexed receiptId, address indexed recipient, uint256 payoutAmount);
    event GrainRedeemed(uint256 indexed receiptId, address indexed redeemer, uint256 netWeightKg);
    event ReceiptImpaired(uint256 indexed receiptId, string reason);

    constructor(address admin) ERC1155("https://anichain.ph{id}.json") {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(WAREHOUSE_OPERATOR_ROLE, admin);
        _grantRole(AUDITOR_ROLE, admin);
    }

    function setCoopVerification(string calldata coopId, bool isVerified) external onlyRole(DEFAULT_ADMIN_ROLE) {
        verifiedCoops[coopId] = isVerified;
        emit CoopVerified(coopId, isVerified);
    }

    function mintReceipt(
        CommodityType commodity,
        uint256 netWeightKg,
        uint256 moisturePercentage,
        string calldata storageLocation,
        string calldata coopId,
        string calldata pcicPolicyId,
        bytes32 qualityCertHash,
        address depositor
    ) external onlyRole(WAREHOUSE_OPERATOR_ROLE) returns (uint256) {
        require(verifiedCoops[coopId], "Cooperative not CDA-verified");
        require(netWeightKg > 0, "Weight must be greater than zero");

        uint256 newReceiptId = _nextReceiptId++;

        {
            ReceiptMetadata storage r = receipts[newReceiptId];
            r.receiptId = newReceiptId;
            r.commodity = commodity;
            r.netWeightKg = netWeightKg;
            r.moisturePercentage = moisturePercentage;
            r.storageLocation = storageLocation;
            r.coopId = coopId;
            r.pcicPolicyId = pcicPolicyId;
            r.qualityCertHash = qualityCertHash;
            r.depositor = depositor;
            r.status = Status.MINTED;
            r.timestamp = block.timestamp;
        }

        _mint(depositor, newReceiptId, 1, "");

        emit ReceiptMinted(newReceiptId, depositor, coopId, netWeightKg);
        return newReceiptId;
    }

    function updatePostDryingMetrics(
        uint256 receiptId,
        uint256 driedWeightKg,
        uint256 finalMoisture
    ) external onlyRole(WAREHOUSE_OPERATOR_ROLE) {
        ReceiptMetadata storage receipt = receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status == Status.MINTED, "Cannot modify pledged or settled receipt");
        receipt.netWeightKg = driedWeightKg;
        receipt.moisturePercentage = finalMoisture;

        emit WeightUpdatedAfterDrying(receiptId, driedWeightKg, finalMoisture);
    }

    function pledgeCollateral(uint256 receiptId, address lenderEscrow) external {
        ReceiptMetadata storage receipt = receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status == Status.MINTED, "Receipt not available to pledge");
        require(balanceOf(msg.sender, receiptId) == 1, "Must own receipt token");

        receipt.status = Status.PLEDGED_AS_COLLATERAL;
        receipt.lenderEscrow = lenderEscrow;

        _inProtocolTransfer = true;
        _safeTransferFrom(msg.sender, lenderEscrow, receiptId, 1, "");
        _inProtocolTransfer = false;

        emit CollateralPledged(receiptId, lenderEscrow);
    }

    function settleLoan(uint256 receiptId, address recipient, uint256 payoutAmount) external {
        ReceiptMetadata storage receipt = receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status == Status.PLEDGED_AS_COLLATERAL, "Receipt not pledged");
        // slither-disable-next-line timestamp
        require(msg.sender == receipt.lenderEscrow, "Only lender escrow can settle");

        receipt.status = Status.SETTLED;
        _inProtocolTransfer = true;
        _safeTransferFrom(receipt.lenderEscrow, recipient, receiptId, 1, "");
        _inProtocolTransfer = false;

        emit LoanSettled(receiptId, recipient, payoutAmount);
    }

    function redeemReceipt(uint256 receiptId) external {
        ReceiptMetadata storage receipt = receipts[receiptId];
        // slither-disable-next-line timestamp
        require(
            receipt.status == Status.MINTED || receipt.status == Status.SETTLED,
            "Receipt locked in collateral or already redeemed"
        );
        require(balanceOf(msg.sender, receiptId) == 1, "Must own receipt token");

        receipt.status = Status.REDEEMED;
        _burn(msg.sender, receiptId, 1);

        emit GrainRedeemed(receiptId, msg.sender, receipt.netWeightKg);
    }

    function flagCalamityImpairment(uint256 receiptId, string calldata reason) external onlyRole(AUDITOR_ROLE) {
        ReceiptMetadata storage receipt = receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status != Status.REDEEMED, "Already redeemed");
        receipt.status = Status.IMPAIRED;

        emit ReceiptImpaired(receiptId, reason);
    }

    bool private _inProtocolTransfer;

    function _update(address from, address to, uint256[] memory ids, uint256[] memory values) internal override {
        if (from != address(0) && to != address(0) && !_inProtocolTransfer) {
            for (uint256 i = 0; i < ids.length; i++) {
                Status s = receipts[ids[i]].status;
                // slither-disable-next-line timestamp
                require(s != Status.PLEDGED_AS_COLLATERAL && s != Status.IMPAIRED, "Receipt locked in collateral or impaired");
            }
        }
        super._update(from, to, ids, values);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC1155, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
