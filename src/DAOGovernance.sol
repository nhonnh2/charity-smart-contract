// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CharityPlatform.sol";

contract DAOGovernance is IDAOGovernance, AccessControl, ReentrancyGuard {
    CharityPlatform public platform;

    // Voting data
    struct Voting {
        address subject;
        bytes callData;
        uint256 startTime;
        uint256 endTime;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 totalStake;
        bool executed;
        mapping(address => VoterInfo) voters;
    }

    struct VoterInfo {
        bool hasVoted;
        bool support;
        uint256 stake;
    }

    // Simplified struct for external viewing
    struct VotingSummary {
        address subject;
        uint256 startTime;
        uint256 endTime;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 totalStake;
        bool executed;
    }

    // Voting storage
    mapping(uint256 => Voting) public votings;
    uint256 public votingCounter;

    // Review reward pool
    uint256 public reviewRewardPool;

    // Events
    event VotingCreated(uint256 indexed votingId, address indexed subject, uint256 endTime);
    event VoteCast(uint256 indexed votingId, address indexed voter, bool support, uint256 stake);
    event VotingExecuted(uint256 indexed votingId, bool approved);
    event RewardDistributed(address indexed reviewer, uint256 amount);

    constructor(address _platform) {
        platform = CharityPlatform(_platform);
        _grantRole(DEFAULT_ADMIN_ROLE, _platform);
    }

    modifier onlyPlatform() {
        require(msg.sender == address(platform), "Only platform");
        _;
    }

    modifier onlyDAOMember() {
        require(platform.hasRole(platform.DAO_MEMBER_ROLE(), msg.sender), "Only DAO member");
        _;
    }

    // DAO members can create votings
    function createVoting(address subject, bytes calldata data, uint256 duration)
        external
        override
        onlyDAOMember
        returns (uint256)
    {
        require(subject != address(0), "Invalid subject");
        require(duration >= 1 days && duration <= 7 days, "Invalid duration");

        uint256 votingId = votingCounter++;
        Voting storage newVoting = votings[votingId];
        newVoting.subject = subject;
        newVoting.callData = data;
        newVoting.startTime = block.timestamp;
        newVoting.endTime = block.timestamp + duration;

        emit VotingCreated(votingId, subject, newVoting.endTime);

        return votingId;
    }

    // DAO members can vote with stake
    function vote(uint256 votingId, bool support, uint256 stake) external payable override onlyDAOMember nonReentrant {
        require(votingId < votingCounter, "Invalid voting ID");
        Voting storage voting = votings[votingId];

        require(block.timestamp < voting.endTime, "Voting ended");
        require(!voting.voters[msg.sender].hasVoted, "Already voted");
        require(stake >= platform.reviewerStake(), "Insufficient stake");

        // Transfer stake from voter
        require(msg.value >= stake, "Insufficient funds");

        // Record vote
        voting.voters[msg.sender] = VoterInfo({hasVoted: true, support: support, stake: stake});

        if (support) {
            voting.forVotes += stake;
        } else {
            voting.againstVotes += stake;
        }

        voting.totalStake += stake;

        emit VoteCast(votingId, msg.sender, support, stake);

        // Return excess funds
        if (msg.value > stake) {
            payable(msg.sender).transfer(msg.value - stake);
        }
    }

    // Execute voting after end time
    function executeVoting(uint256 votingId) external override nonReentrant {
        require(votingId < votingCounter, "Invalid voting ID");
        Voting storage voting = votings[votingId];

        require(block.timestamp >= voting.endTime, "Voting not ended");
        require(!voting.executed, "Already executed");

        voting.executed = true;

        // Calculate result
        bool approved = false;
        uint256 supportPercentage = 0;

        if (voting.totalStake > 0) {
            supportPercentage = (voting.forVotes * 10000) / voting.totalStake;
            approved = supportPercentage >= platform.minimumApprovalPercentage();
        }

        // Distribute rewards to voters who voted correctly
        address[] memory voters = getVoters();
        for (uint256 i = 0; i < voters.length; i++) {
            address voter = voters[i];
            VoterInfo storage voterInfo = voting.voters[voter];

            if (voterInfo.support == approved) {
                // Voter was right, return stake + reward
                uint256 reward = platform.reviewerReward();
                uint256 total = voterInfo.stake + reward;

                payable(voter).transfer(total);

                emit RewardDistributed(voter, reward);
            } else {
                // Voter was wrong, they lose stake
                // Stake is kept in contract for future rewards
                reviewRewardPool += voterInfo.stake;
            }
        }

        // Execute the call if approved
        if (approved) {
            (bool success,) = voting.subject.call(voting.callData);
            require(success, "Execution failed");
        }

        emit VotingExecuted(votingId, approved);
    }

    // View functions
    function getVotingResult(uint256 votingId)
        external
        view
        override
        returns (bool approved, uint256 supportPercentage)
    {
        require(votingId < votingCounter, "Invalid voting ID");
        Voting storage voting = votings[votingId];

        if (voting.totalStake > 0) {
            supportPercentage = (voting.forVotes * 10000) / voting.totalStake;
            approved = supportPercentage >= platform.minimumApprovalPercentage();
        }
    }

    function getVoting(uint256 votingId) external view returns (VotingSummary memory) {
        require(votingId < votingCounter, "Invalid voting ID");
        Voting storage voting = votings[votingId];

        return VotingSummary({
            subject: voting.subject,
            startTime: voting.startTime,
            endTime: voting.endTime,
            forVotes: voting.forVotes,
            againstVotes: voting.againstVotes,
            totalStake: voting.totalStake,
            executed: voting.executed
        });
    }

    function getVoters() internal pure returns (address[] memory) {
        // Implementation would track voters array
        // Placeholder for simplified example
        return new address[](0);
    }

    // Receive function to accept ETH
    receive() external payable {}
}
