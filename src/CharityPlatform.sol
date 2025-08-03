// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CampaignFactory.sol";
import "./DAOGovernance.sol";
import "./ReputationManager.sol";
import "./Treasury.sol";

contract CharityPlatform is AccessControl, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant DAO_MEMBER_ROLE = keccak256("DAO_MEMBER_ROLE");

    // Platform state
    CampaignFactory public campaignFactory;
    DAOGovernance public daoGovernance;
    ReputationManager public reputationManager;
    Treasury public treasury;

    // Platform settings
    uint256 public platformFee; // Basis points (100 = 1%)
    uint256 public reviewerStake; // Required stake for campaign reviewers
    uint256 public reviewerReward; // Reward for correct reviews
    uint256 public minimumApprovalPercentage; // Min % to approve campaign
    uint256 public minimumFundingPercentage; // Min % funding to continue (80%)

    // Events
    event PlatformFeeUpdated(uint256 oldFee, uint256 newFee);
    event ContractAddressesUpdated(
        address campaignFactory, address daoGovernance, address reputationManager, address treasury
    );

    constructor() {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);

        // Default settings
        platformFee = 250; // 2.5%
        reviewerStake = 0.1 ether;
        reviewerReward = 0.02 ether;
        minimumApprovalPercentage = 6000; // 60%
        minimumFundingPercentage = 8000; // 80%
    }

    // Setup contract addresses
    function setContractAddresses(
        address _campaignFactory,
        address _daoGovernance,
        address _reputationManager,
        address _treasury
    ) external onlyRole(ADMIN_ROLE) {
        campaignFactory = CampaignFactory(_campaignFactory);
        daoGovernance = DAOGovernance(payable(_daoGovernance));
        reputationManager = ReputationManager(_reputationManager);
        treasury = Treasury(payable(_treasury));

        emit ContractAddressesUpdated(_campaignFactory, _daoGovernance, _reputationManager, _treasury);
    }

    // Update platform fee
    function setPlatformFee(uint256 _platformFee) external onlyRole(ADMIN_ROLE) {
        require(_platformFee <= 1000, "Fee too high"); // Max 10%
        uint256 oldFee = platformFee;
        platformFee = _platformFee;
        emit PlatformFeeUpdated(oldFee, _platformFee);
    }

    // Emergency pause
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // Methods for governance transition
    function addDAOMember(address member) external onlyRole(ADMIN_ROLE) {
        _grantRole(DAO_MEMBER_ROLE, member);
    }

    function removeDAOMember(address member) external onlyRole(ADMIN_ROLE) {
        revokeRole(DAO_MEMBER_ROLE, member);
    }

    // View methods
    function calculateFee(uint256 amount) public view returns (uint256) {
        return (amount * platformFee) / 10000;
    }
}
