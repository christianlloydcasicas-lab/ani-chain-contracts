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

    function setCoopVerification(string calldata _coopId, bool _isVerified) external onlyRole(DEFAULT_ADMIN_ROLE) {
        verifiedCoops[_coopId] = _isVerified;
        emit CoopVerified(_coopId, _isVerified);
    }

    function mintReceipt(
        CommodityType _commodity,
        uint256 _netWeightKg,
        uint256 _moisturePercentage,
        string calldata _storageLocation,
        string calldata _coopId,
        string calldata _pcicPolicyId,
        bytes32 _qualityCertHash,
        address _depositor
    ) external onlyRole(WAREHOUSE_OPERATOR_ROLE) returns (uint256) {
        require(verifiedCoops[_coopId], "Cooperative not CDA-verified");
        require(_netWeightKg > 0, "Weight must be greater than zero");

        uint256 newReceiptId = _nextReceiptId++;

        {
            ReceiptMetadata storage r = receipts[newReceiptId];
            r.receiptId = newReceiptId;
            r.commodity = _commodity;
            r.netWeightKg = _netWeightKg;
            r.moisturePercentage = _moisturePercentage;
            r.storageLocation = _storageLocation;
            r.coopId = _coopId;
            r.pcicPolicyId = _pcicPolicyId;
            r.qualityCertHash = _qualityCertHash;
            r.depositor = _depositor;
            r.status = Status.MINTED;
            r.timestamp = block.timestamp;
        }

        _mint(_depositor, newReceiptId, 1, "");

        emit ReceiptMinted(newReceiptId, _depositor, _coopId, _netWeightKg);
        return newReceiptId;
    }

    function updatePostDryingMetrics(
        uint256 _receiptId,
        uint256 _driedWeightKg,
        uint256 _finalMoisture
    ) external onlyRole(WAREHOUSE_OPERATOR_ROLE) {
        ReceiptMetadata storage receipt = receipts[_receiptId];
        require(receipt.status == Status.MINTED, "Cannot modify pledged or settled receipt");
        receipt.netWeightKg = _driedWeightKg;
        receipt.moisturePercentage = _finalMoisture;

        emit WeightUpdatedAfterDrying(_receiptId, _driedWeightKg, _finalMoisture);
    }

    function pledgeCollateral(uint256 _receiptId, address _lenderEscrow) external {
        ReceiptMetadata storage receipt = receipts[_receiptId];
        require(receipt.status == Status.MINTED, "Receipt not available to pledge");
        require(balanceOf(msg.sender, _receiptId) == 1, "Must own receipt token");

        receipt.status = Status.PLEDGED_AS_COLLATERAL;
        receipt.lenderEscrow = _lenderEscrow;

        _safeTransferFrom(msg.sender, _lenderEscrow, _receiptId, 1, "");

        emit CollateralPledged(_receiptId, _lenderEscrow);
    }

    function settleLoan(uint256 _receiptId, address _recipient, uint256 _payoutAmount) external {
        ReceiptMetadata storage receipt = receipts[_receiptId];
        require(receipt.status == Status.PLEDGED_AS_COLLATERAL, "Receipt not pledged");
        require(msg.sender == receipt.lenderEscrow, "Only lender escrow can settle");

        receipt.status = Status.SETTLED;
        _safeTransferFrom(receipt.lenderEscrow, _recipient, _receiptId, 1, "");

        emit LoanSettled(_receiptId, _recipient, _payoutAmount);
    }

    function redeemReceipt(uint256 _receiptId) external {
        ReceiptMetadata storage receipt = receipts[_receiptId];
        require(
            receipt.status == Status.MINTED || receipt.status == Status.SETTLED,
            "Receipt locked in collateral or already redeemed"
        );
        require(balanceOf(msg.sender, _receiptId) == 1, "Must own receipt token");

        receipt.status = Status.REDEEMED;
        _burn(msg.sender, _receiptId, 1);

        emit GrainRedeemed(_receiptId, msg.sender, receipt.netWeightKg);
    }

    function flagCalamityImpairment(uint256 _receiptId, string calldata _reason) external onlyRole(AUDITOR_ROLE) {
        ReceiptMetadata storage receipt = receipts[_receiptId];
        require(receipt.status != Status.REDEEMED, "Already redeemed");
        receipt.status = Status.IMPAIRED;

        emit ReceiptImpaired(_receiptId, _reason);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC1155, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
