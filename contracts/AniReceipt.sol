// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

error InvalidAddress();
error UnverifiedLender();

/**
 * @title AniReceipt
 * @notice Upgraded Tokenized Warehouse Receipt (ERC-1155) for Ani Chain (Isabela, PH)
 * @dev Aligned with Act No. 2137, RA 11057 (PPSA), and Zero-Wallet Relayer workflows.
 */
contract AniReceipt is ERC1155, AccessControl, ReentrancyGuard {
    bytes32 public constant WAREHOUSE_OPERATOR_ROLE = keccak256("WAREHOUSE_OPERATOR_ROLE");
    bytes32 public constant AUDITOR_ROLE = keccak256("AUDITOR_ROLE");
    bytes32 public constant RELAYER_ROLE = keccak256("RELAYER_ROLE");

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
        string paperQuedanNo;          // Act No. 2137 physical quedan ref (e.g., "QDN-2026-0003")
        uint256 priorWarehouseLienPhp; // Existing warehouse storage/drying charges in PHP
        bytes32 qualityCertHash;
        bytes32 ppsaNoticeHash;        // RA 11057 / chattel security agreement fingerprint
        address depositor;
        address lenderEscrow;
        Status status;
        uint256 timestamp;
        bool isImpaired;
        uint256 updatedAt;
    }

    struct MintArgs {
        CommodityType commodity;
        uint256 netWeightKg;
        uint256 moisturePercentage;
        string storageLocation;
        string coopId;
        string pcicPolicyId;
        string paperQuedanNo;
        uint256 priorWarehouseLienPhp;
        bytes32 qualityCertHash;
        address depositor;
    }

    uint256 private _nextReceiptId = 1;
    uint256 public activeTokenizedWeightKg;
    uint256 public cumulativeTokenizedWeightKg;

    mapping(uint256 => ReceiptMetadata) private _receipts;
    mapping(string => bool) public verifiedCoops;
    mapping(address => bool) public verifiedLenders;
    event LenderVerified(address indexed bank, bool ok);
    mapping(bytes32 => bool) public tokenizedQuedans;

    bool private _inProtocolTransfer;

    event CoopVerified(string coopId, bool status);
    event ReceiptMinted(
        uint256 indexed receiptId,
        address indexed depositor,
        string coopId,
        uint256 netWeightKg,
        string paperQuedanNo,
        uint256 priorWarehouseLienPhp
    );
    event WeightUpdatedAfterDrying(uint256 indexed receiptId, uint256 newWeightKg, uint256 newMoisture);
    event CollateralPledged(uint256 indexed receiptId, address indexed lenderEscrow, bytes32 ppsaNoticeHash);
    event LoanSettled(uint256 indexed receiptId, address indexed recipient, uint256 payoutAmount);
    event GrainRedeemed(uint256 indexed receiptId, address indexed redeemer, uint256 netWeightKg);
    event ReceiptImpaired(uint256 indexed receiptId, string reason);

    constructor(address admin) ERC1155("https://anichain.ph{id}.json") {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(WAREHOUSE_OPERATOR_ROLE, admin);
        _grantRole(AUDITOR_ROLE, admin);
        _grantRole(RELAYER_ROLE, admin);
    }

    /// @notice Returns full ReceiptMetadata struct without hitting EVM 16-slot stack limits
    function receipts(uint256 receiptId) external view returns (ReceiptMetadata memory) {
        return _receipts[receiptId];
    }

    function totalReceiptsMinted() external view returns (uint256) {
        return _nextReceiptId - 1;
    }

    function setLenderVerification(address bank, bool ok) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (bank == address(0)) revert InvalidAddress();
        verifiedLenders[bank] = ok;
        emit LenderVerified(bank, ok);
    }

    function setCoopVerification(string calldata coopId, bool isVerified) external onlyRole(DEFAULT_ADMIN_ROLE) {
        verifiedCoops[coopId] = isVerified;
        emit CoopVerified(coopId, isVerified);
    }

    function mintReceiptWithQuedan(MintArgs memory args)
        public
        onlyRole(WAREHOUSE_OPERATOR_ROLE)
        returns (uint256)
    {
        require(verifiedCoops[args.coopId], "Cooperative not CDA-verified");
        require(args.netWeightKg > 0, "Weight must be greater than zero");
        require(args.depositor != address(0), "Invalid depositor");

        if (bytes(args.paperQuedanNo).length > 0) {
            bytes32 quedanHash = keccak256(abi.encode(args.coopId, args.paperQuedanNo));
            require(!tokenizedQuedans[quedanHash], "Quedan already tokenized");
            tokenizedQuedans[quedanHash] = true;
        }

        uint256 newReceiptId = _nextReceiptId++;
        ReceiptMetadata storage r = _receipts[newReceiptId];
        r.receiptId = newReceiptId;
        r.commodity = args.commodity;
        r.netWeightKg = args.netWeightKg;
        r.moisturePercentage = args.moisturePercentage;
        r.storageLocation = args.storageLocation;
        r.coopId = args.coopId;
        r.pcicPolicyId = args.pcicPolicyId;
        r.paperQuedanNo = args.paperQuedanNo;
        r.priorWarehouseLienPhp = args.priorWarehouseLienPhp;
        r.qualityCertHash = args.qualityCertHash;
        r.depositor = args.depositor;
        r.status = Status.MINTED;
        r.timestamp = block.timestamp;
        r.updatedAt = block.timestamp;

        activeTokenizedWeightKg += args.netWeightKg;
        cumulativeTokenizedWeightKg += args.netWeightKg;

        emit ReceiptMinted(
            newReceiptId,
            args.depositor,
            args.coopId,
            args.netWeightKg,
            args.paperQuedanNo,
            args.priorWarehouseLienPhp
        );
        _mint(args.depositor, newReceiptId, 1, "");

        return newReceiptId;
    }

    /// @notice Backward-compatible 8-argument mint signature for existing tests and scripts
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
        return mintReceiptWithQuedan(
            MintArgs({
                commodity: commodity,
                netWeightKg: netWeightKg,
                moisturePercentage: moisturePercentage,
                storageLocation: storageLocation,
                coopId: coopId,
                pcicPolicyId: pcicPolicyId,
                paperQuedanNo: "",
                priorWarehouseLienPhp: 0,
                qualityCertHash: qualityCertHash,
                depositor: depositor
            })
        );
    }

    function updatePostDryingMetrics(
        uint256 receiptId,
        uint256 driedWeightKg,
        uint256 finalMoisture
    ) external onlyRole(WAREHOUSE_OPERATOR_ROLE) {
        ReceiptMetadata storage receipt = _receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status == Status.MINTED, "Cannot modify pledged or settled receipt");
        require(driedWeightKg > 0, "Weight must be greater than zero");

        uint256 oldWeight = receipt.netWeightKg;
        activeTokenizedWeightKg = activeTokenizedWeightKg - oldWeight + driedWeightKg;
        cumulativeTokenizedWeightKg = cumulativeTokenizedWeightKg - oldWeight + driedWeightKg;

        require(receipt.timestamp != 0 && driedWeightKg > 0 && driedWeightKg <= receipt.netWeightKg && finalMoisture <= 10000, "Invalid bounds");
        receipt.netWeightKg = driedWeightKg;
        receipt.moisturePercentage = finalMoisture;
        receipt.updatedAt = block.timestamp;

        emit WeightUpdatedAfterDrying(receiptId, driedWeightKg, finalMoisture);
    }

    function pledgeCollateral(uint256 receiptId, address lenderEscrow) external nonReentrant {
        // slither-disable-next-line timestamp
        require(!_receipts[receiptId].isImpaired, "Receipt not available to pledge");
        if (!verifiedLenders[lenderEscrow]) revert UnverifiedLender();
        _executePledge(receiptId, msg.sender, lenderEscrow, bytes32(0));
    }

    function pledgeCollateralByRelayer(
        uint256 receiptId,
        address lenderEscrow,
        bytes32 ppsaNoticeHash
    ) external onlyRole(RELAYER_ROLE) {
        address holder = _receipts[receiptId].depositor;
        require(balanceOf(holder, receiptId) == 1, "Depositor no longer holds receipt");
        _executePledge(receiptId, holder, lenderEscrow, ppsaNoticeHash);
    }

    function _executePledge(
        uint256 receiptId,
        address holder,
        address lenderEscrow,
        bytes32 ppsaNoticeHash
    ) internal {
        ReceiptMetadata storage receipt = _receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.status == Status.MINTED, "Receipt not available to pledge");
        require(lenderEscrow != address(0), "Invalid lender escrow");
        require(balanceOf(holder, receiptId) == 1, "Must own receipt token");

        receipt.status = Status.PLEDGED_AS_COLLATERAL;
        receipt.lenderEscrow = lenderEscrow;
        receipt.ppsaNoticeHash = ppsaNoticeHash;
        receipt.updatedAt = block.timestamp;

        emit CollateralPledged(receiptId, lenderEscrow, ppsaNoticeHash);
    _inProtocolTransfer = true;
        _safeTransferFrom(holder, lenderEscrow, receiptId, 1, "");
        _inProtocolTransfer = false;

        }

    function settleLoan(uint256 receiptId, address recipient, uint256 payoutAmount) external nonReentrant {
        // slither-disable-next-line timestamp
        require(msg.sender == _receipts[receiptId].lenderEscrow, "Only lender escrow can settle");
        _executeSettle(receiptId, recipient, payoutAmount);
    }

    function settleLoanByRelayer(
        uint256 receiptId,
        address recipient,
        uint256 payoutAmount
    ) external onlyRole(RELAYER_ROLE) {
        _executeSettle(receiptId, recipient, payoutAmount);
    }

    function _executeSettle(uint256 receiptId, address recipient, uint256 payoutAmount) internal {
        ReceiptMetadata storage receipt = _receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.timestamp != 0 && receipt.status == Status.PLEDGED_AS_COLLATERAL, "Receipt not pledged");
        require(recipient != address(0), "Invalid recipient");

        address escrow = receipt.lenderEscrow;
        receipt.status = Status.SETTLED;
        receipt.updatedAt = block.timestamp;

        emit LoanSettled(receiptId, recipient, payoutAmount);
    _inProtocolTransfer = true;
        _safeTransferFrom(escrow, recipient, receiptId, 1, "");
        _inProtocolTransfer = false;

        }

    function redeemReceipt(uint256 receiptId) external nonReentrant {
        ReceiptMetadata storage receipt = _receipts[receiptId];
        // slither-disable-next-line timestamp
        require(
            receipt.timestamp != 0 && !receipt.isImpaired && (receipt.status == Status.MINTED || receipt.status == Status.SETTLED),
            "Receipt locked in collateral or already redeemed"
        );
        require(balanceOf(msg.sender, receiptId) == 1, "Must own receipt token");

        activeTokenizedWeightKg -= receipt.netWeightKg;
        receipt.status = Status.REDEEMED;
        receipt.updatedAt = block.timestamp;

        emit GrainRedeemed(receiptId, msg.sender, receipt.netWeightKg);
    _burn(msg.sender, receiptId, 1);

        }

    function flagCalamityImpairment(uint256 receiptId, string calldata reason) external onlyRole(AUDITOR_ROLE) {
        ReceiptMetadata storage receipt = _receipts[receiptId];
        // slither-disable-next-line timestamp
        require(receipt.timestamp != 0 && receipt.status != Status.REDEEMED, "Invalid or redeemed");
        receipt.isImpaired = true;
        receipt.updatedAt = block.timestamp;

        emit ReceiptImpaired(receiptId, reason);
    }

    function _update(address from, address to, uint256[] memory ids, uint256[] memory values) internal override {
        if (from != address(0) && to != address(0) && !_inProtocolTransfer) {
            for (uint256 i = 0; i < ids.length; i++) {
                Status s = _receipts[ids[i]].status;
                // slither-disable-next-line timestamp
                // forge-lint: disable-next-line(require-revert-in-loop)
                // slither-disable-next-line timestamp
                require(s != Status.PLEDGED_AS_COLLATERAL && !_receipts[ids[i]].isImpaired, "Receipt locked or impaired"); // forge-lint: disable-line(require-revert-in-loop)
            }
        }
        super._update(from, to, ids, values);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC1155, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
