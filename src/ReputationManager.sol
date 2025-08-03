// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CharityPlatform.sol";

contract ReputationManager is IReputationManager, AccessControl {
    CharityPlatform public platform;

    // Reputation storage
    mapping(address => uint256) public userReputation;

    // DAO membership thresholds
    uint256 public daoMembershipThreshold = 1000;

    // Events
    event ReputationChanged(address indexed user, int256 change, uint256 newTotal);
    event DAOMembershipThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);

    constructor(address _platform) {
        platform = CharityPlatform(_platform);
        _grantRole(DEFAULT_ADMIN_ROLE, _platform);
    }

    modifier onlyCampaign() {
        require(platform.campaignFactory().isCampaign(msg.sender), "Only campaigns");
        _;
    }

    modifier onlyPlatform() {
        require(msg.sender == address(platform), "Only platform");
        _;
    }

    // Called by campaigns when they're successfully completed
    function increaseReputation(address user, uint256 amount) external override onlyCampaign {
        userReputation[user] += amount;
        emit ReputationChanged(user, int256(amount), userReputation[user]);

        // Check if user qualifies for DAO membership
        if (userReputation[user] >= daoMembershipThreshold && !platform.hasRole(platform.DAO_MEMBER_ROLE(), user)) {
            platform.addDAOMember(user);
        }
    }

    // Called by campaigns when they fail or are canceled
    function decreaseReputation(address user, uint256 amount) external override onlyCampaign {
        uint256 actualAmount = amount > userReputation[user] ? userReputation[user] : amount;

        userReputation[user] -= actualAmount;
        emit ReputationChanged(user, -int256(actualAmount), userReputation[user]);

        // Check if user no longer qualifies for DAO
        if (userReputation[user] < daoMembershipThreshold && platform.hasRole(platform.DAO_MEMBER_ROLE(), user)) {
            platform.removeDAOMember(user);
        }
    }

    // Set DAO membership threshold
    function setDAOMembershipThreshold(uint256 threshold) external onlyPlatform {
        uint256 oldThreshold = daoMembershipThreshold;
        daoMembershipThreshold = threshold;
        emit DAOMembershipThresholdUpdated(oldThreshold, threshold);
    }

    // View functions
    function getUserReputation(address user) external view override returns (uint256) {
        return userReputation[user];
    }

    function isDAOMember(address user) external view override returns (bool) {
        return platform.hasRole(platform.DAO_MEMBER_ROLE(), user);
    }
}
