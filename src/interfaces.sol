// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// OpenZeppelin libraries for security best practices
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

import {Milestone, MilestoneState} from "./Types.sol";

// Interface cho chiến dịch từ thiện
interface ICampaign {
    enum CampaignState {
        Created,
        Approved,
        Fundraising,
        Revising,
        Implementing,
        Completed,
        Refunded,
        Canceled
    }

    function getState() external view returns (CampaignState);
    function getMilestoneCount() external view returns (uint256);
    function getMilestone(uint256 index) external view returns (Milestone memory);
    function contribute() external payable;
    function approveMilestone(uint256 milestoneIndex) external;
    function rejectMilestone(uint256 milestoneIndex) external;
    function submitEvidence(uint256 milestoneIndex, bytes calldata evidence) external;
    function refund() external;
    function requestAdditionalFunding(uint256 amount, string calldata reason) external;
}

// Interface cho DAO Governance
interface IDAOGovernance {
    function createVoting(address subject, bytes calldata data, uint256 duration) external returns (uint256);
    function vote(uint256 votingId, bool support, uint256 stake) external payable;
    function executeVoting(uint256 votingId) external;
    function getVotingResult(uint256 votingId) external view returns (bool approved, uint256 supportPercentage);
}

// Interface cho Reputation Manager
interface IReputationManager {
    function getUserReputation(address user) external view returns (uint256);
    function increaseReputation(address user, uint256 amount) external;
    function decreaseReputation(address user, uint256 amount) external;
    function isDAOMember(address user) external view returns (bool);
}
