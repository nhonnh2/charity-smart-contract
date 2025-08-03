// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CharityPlatform.sol";
import "./Campaign.sol";
import {Milestone, MilestoneState} from "./Types.sol";

contract CampaignFactory is AccessControl, ReentrancyGuard {
    CharityPlatform public platform;

    // Campaign tracking

    mapping(address => bool) public isCampaign;
    address[] public campaigns;
    mapping(address => address[]) public creatorCampaigns;

    // Rate limiting to prevent spam
    mapping(address => uint256) public lastCampaignCreationTime;
    uint256 public constant CREATION_COOLDOWN = 1 days;

    // Events
    event CampaignCreated(
        address indexed campaignAddress, address indexed creator, string title, uint256 targetAmount, uint256 deadline
    );

    constructor(address _platform) {
        platform = CharityPlatform(_platform);
        _grantRole(DEFAULT_ADMIN_ROLE, _platform);
    }

    modifier onlyPlatform() {
        require(msg.sender == address(platform), "Only platform");
        _;
    }

    function createCampaign(
        string calldata title,
        string calldata description,
        uint256 targetAmount,
        uint256 deadline,
        Milestone[] calldata milestones
    ) external nonReentrant returns (address) {
        require(bytes(title).length > 0, "Empty title");
        require(targetAmount > 0, "Invalid target");
        require(deadline > block.timestamp + 7 days, "Deadline too soon");
        require(milestones.length > 0, "No milestones");

        // Rate limiting
        require(block.timestamp >= lastCampaignCreationTime[msg.sender] + CREATION_COOLDOWN, "Creation on cooldown");
        lastCampaignCreationTime[msg.sender] = block.timestamp;

        // Reputation check
        IReputationManager reputationManager = platform.reputationManager();
        uint256 reputation = reputationManager.getUserReputation(msg.sender);
        require(reputation >= 10, "Insufficient reputation");

        // Create campaign contract
        Campaign newCampaign = new Campaign(address(platform), msg.sender, title, description, targetAmount, deadline);

        // Setup milestones
        for (uint256 i = 0; i < milestones.length; i++) {
            newCampaign.addMilestone(
                milestones[i].description, milestones[i].amount, milestones[i].startTime, milestones[i].endTime
            );
        }

        // Register campaign
        address campaignAddress = address(newCampaign);
        isCampaign[campaignAddress] = true;
        campaigns.push(campaignAddress);
        creatorCampaigns[msg.sender].push(campaignAddress);

        // // Pay platform fee
        // uint256 fee = platform.calculateFee(targetAmount);
        // require(msg.value >= fee, "Insufficient fee");
        // payable(address(platform.treasury())).transfer(fee);

        // // Refund excess fee
        // if (msg.value > fee) {
        //     payable(msg.sender).transfer(msg.value - fee);
        // }

        emit CampaignCreated(campaignAddress, msg.sender, title, targetAmount, deadline);

        return campaignAddress;
    }

    function getCampaignCount() external view returns (uint256) {
        return campaigns.length;
    }

    function getUserCampaigns(address user) external view returns (address[] memory) {
        return creatorCampaigns[user];
    }
}
