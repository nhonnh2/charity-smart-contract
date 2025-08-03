// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CharityPlatform.sol";
import {Milestone, MilestoneState} from "./Types.sol";

contract Campaign is ICampaign, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // Campaign basics
    CharityPlatform public platform;
    address public creator;
    string public title;
    string public description;
    uint256 public targetAmount;
    uint256 public deadline;
    uint256 public totalFundsRaised;
    uint256 public totalFundsDisbursed;
    CampaignState public state;

    // Milestone management
    Milestone[] public milestones;
    uint256 public currentMilestoneIndex;

    // Contributors tracking
    mapping(address => uint256) public contributions;
    address[] public contributors;

    // Additional funding requests
    struct FundingRequest {
        uint256 amount;
        string reason;
        uint256 votingId;
        bool approved;
    }

    FundingRequest[] public fundingRequests;

    // Events
    event ContributionReceived(address indexed contributor, uint256 amount);
    event MilestoneUpdated(uint256 indexed index, MilestoneState state);
    event FundsWithdrawn(uint256 amount, uint256 milestoneIndex);
    event CampaignStateChanged(CampaignState oldState, CampaignState newState);
    event RefundIssued(address indexed contributor, uint256 amount);
    event AdditionalFundingRequested(uint256 amount, string reason, uint256 votingId);

    modifier onlyCreator() {
        require(msg.sender == creator, "Only creator");
        _;
    }

    modifier onlyDAO() {
        require(
            platform.hasRole(platform.DAO_MEMBER_ROLE(), msg.sender) || msg.sender == address(platform.daoGovernance()),
            "Only DAO"
        );
        _;
    }

    modifier inState(CampaignState _state) {
        require(state == _state, "Invalid state");
        _;
    }

    constructor(
        address _platform,
        address _creator,
        string memory _title,
        string memory _description,
        uint256 _targetAmount,
        uint256 _deadline
    ) {
        platform = CharityPlatform(_platform);
        creator = _creator;
        title = _title;
        description = _description;
        targetAmount = _targetAmount;
        deadline = _deadline;
        state = CampaignState.Created;
    }

    function addMilestone(string calldata _description, uint256 _amount, uint256 _startTime, uint256 _endTime)
        external
    {
        require(msg.sender == address(platform.campaignFactory()), "Only factory");
        require(_amount > 0, "Invalid amount");
        require(_startTime < _endTime, "Invalid timeframe");

        milestones.push(
            Milestone({
                description: _description,
                amount: _amount,
                startTime: _startTime,
                endTime: _endTime,
                evidence: bytes(""),
                state: MilestoneState.Pending
            })
        );
    }

    // Submit campaign for DAO review
    function submitForReview() external onlyCreator inState(CampaignState.Created) {
        IDAOGovernance dao = platform.daoGovernance();
        bytes memory callData = abi.encodeWithSignature("reviewCampaign(address)", address(this));
        dao.createVoting(address(this), callData, 3 days);
    }

    // Called by DAO after voting
    function approveCampaign() external onlyDAO inState(CampaignState.Created) {
        state = CampaignState.Approved;
        emit CampaignStateChanged(CampaignState.Created, CampaignState.Approved);

        // Start fundraising
        state = CampaignState.Fundraising;
        emit CampaignStateChanged(CampaignState.Approved, CampaignState.Fundraising);
    }

    function rejectCampaign() external onlyDAO inState(CampaignState.Created) {
        state = CampaignState.Canceled;
        emit CampaignStateChanged(CampaignState.Created, CampaignState.Canceled);
    }

    // Contribution handling
    function contribute() external payable nonReentrant inState(CampaignState.Fundraising) {
        require(block.timestamp <= deadline, "Campaign ended");
        require(msg.value > 0, "Zero contribution");

        // Record contribution
        if (contributions[msg.sender] == 0) {
            contributors.push(msg.sender);
        }
        contributions[msg.sender] += msg.value;
        totalFundsRaised += msg.value;

        emit ContributionReceived(msg.sender, msg.value);

        // Check if target reached
        if (totalFundsRaised >= targetAmount) {
            state = CampaignState.Implementing;
            milestones[0].state = MilestoneState.InProgress;
            currentMilestoneIndex = 0;
            emit CampaignStateChanged(CampaignState.Fundraising, CampaignState.Implementing);
            emit MilestoneUpdated(0, MilestoneState.InProgress);
        }
    }

    // Check fundraising status after deadline
    function finalizeFundraising() external inState(CampaignState.Fundraising) {
        require(block.timestamp > deadline, "Campaign still active");

        uint256 minimumRequired = (targetAmount * platform.minimumFundingPercentage()) / 10000;

        if (totalFundsRaised >= targetAmount) {
            // Success case - start implementation
            state = CampaignState.Implementing;
            milestones[0].state = MilestoneState.InProgress;
            currentMilestoneIndex = 0;
            emit CampaignStateChanged(CampaignState.Fundraising, CampaignState.Implementing);
            emit MilestoneUpdated(0, MilestoneState.InProgress);
        } else if (totalFundsRaised >= minimumRequired) {
            // Partial funding - needs revision
            state = CampaignState.Revising;
            emit CampaignStateChanged(CampaignState.Fundraising, CampaignState.Revising);
        } else {
            // Failed fundraising - enable refunds
            state = CampaignState.Refunded;
            emit CampaignStateChanged(CampaignState.Fundraising, CampaignState.Refunded);
        }
    }

    // Campaign revision when partially funded
    function reviseTargetAndMilestones(uint256 newTarget, Milestone[] calldata newMilestones)
        external
        onlyCreator
        inState(CampaignState.Revising)
    {
        require(newTarget <= totalFundsRaised, "Target exceeds funds");
        require(newMilestones.length > 0, "No milestones");

        targetAmount = newTarget;

        // Clear existing milestones
        uint256 milestoneCount = milestones.length;
        for (uint256 i = 0; i < milestoneCount; i++) {
            delete milestones[i];
        }

        // Add new milestones
        for (uint256 i = 0; i < newMilestones.length; i++) {
            milestones.push(newMilestones[i]);
        }

        // Submit revision for DAO approval
        IDAOGovernance dao = platform.daoGovernance();
        bytes memory callData = abi.encodeWithSignature("reviewRevision(address)", address(this));
        dao.createVoting(address(this), callData, 3 days);
    }

    // DAO approves revision
    function approveRevision() external onlyDAO inState(CampaignState.Revising) {
        state = CampaignState.Implementing;
        milestones[0].state = MilestoneState.InProgress;
        currentMilestoneIndex = 0;
        emit CampaignStateChanged(CampaignState.Revising, CampaignState.Implementing);
        emit MilestoneUpdated(0, MilestoneState.InProgress);
    }

    // DAO rejects revision
    function rejectRevision() external onlyDAO inState(CampaignState.Revising) {
        state = CampaignState.Refunded;
        emit CampaignStateChanged(CampaignState.Revising, CampaignState.Refunded);
    }

    // Refund handling
    function refund() external nonReentrant {
        require(state == CampaignState.Refunded, "Refunds not enabled");
        uint256 amount = contributions[msg.sender];
        require(amount > 0, "Nothing to refund");

        contributions[msg.sender] = 0;
        payable(msg.sender).transfer(amount);

        emit RefundIssued(msg.sender, amount);
    }

    // Milestone management
    function submitEvidence(uint256 milestoneIndex, bytes calldata evidence)
        external
        onlyCreator
        inState(CampaignState.Implementing)
    {
        require(milestoneIndex == currentMilestoneIndex, "Wrong milestone");
        require(milestones[milestoneIndex].state == MilestoneState.InProgress, "Not in progress");

        milestones[milestoneIndex].evidence = evidence;

        // Create DAO voting for milestone approval
        IDAOGovernance dao = platform.daoGovernance();
        bytes memory callData =
            abi.encodeWithSignature("reviewMilestone(address,uint256)", address(this), milestoneIndex);
        dao.createVoting(address(this), callData, 3 days);
    }

    // DAO approves milestone
    function approveMilestone(uint256 milestoneIndex) external onlyDAO inState(CampaignState.Implementing) {
        require(milestoneIndex == currentMilestoneIndex, "Wrong milestone");
        require(milestones[milestoneIndex].state == MilestoneState.InProgress, "Not in progress");

        // Mark milestone as approved
        milestones[milestoneIndex].state = MilestoneState.Approved;
        emit MilestoneUpdated(milestoneIndex, MilestoneState.Approved);

        // Disburse funds to creator
        uint256 amount = milestones[milestoneIndex].amount;
        totalFundsDisbursed += amount;
        payable(creator).transfer(amount);
        emit FundsWithdrawn(amount, milestoneIndex);

        // Check if this was the last milestone
        if (milestoneIndex == milestones.length - 1) {
            state = CampaignState.Completed;
            emit CampaignStateChanged(CampaignState.Implementing, CampaignState.Completed);

            // Increase creator reputation
            IReputationManager repManager = platform.reputationManager();
            repManager.increaseReputation(creator, 100); // +100 reputation points
        } else {
            // Move to next milestone
            currentMilestoneIndex++;
            milestones[currentMilestoneIndex].state = MilestoneState.InProgress;
            emit MilestoneUpdated(currentMilestoneIndex, MilestoneState.InProgress);
        }
    }

    // DAO rejects milestone
    function rejectMilestone(uint256 milestoneIndex) external onlyDAO inState(CampaignState.Implementing) {
        require(milestoneIndex == currentMilestoneIndex, "Wrong milestone");
        require(milestones[milestoneIndex].state == MilestoneState.InProgress, "Not in progress");

        milestones[milestoneIndex].state = MilestoneState.Rejected;
        emit MilestoneUpdated(milestoneIndex, MilestoneState.Rejected);

        // Creator has 30 days to resubmit
        // Implementation continued in cancelCampaignIfMilestoneExpired
    }

    // Check if milestone expired and cancel if necessary
    function cancelCampaignIfMilestoneExpired() external inState(CampaignState.Implementing) {
        require(milestones[currentMilestoneIndex].state == MilestoneState.Rejected, "Not rejected");
        require(block.timestamp > milestones[currentMilestoneIndex].endTime + 30 days, "Not expired yet");

        state = CampaignState.Canceled;
        emit CampaignStateChanged(CampaignState.Implementing, CampaignState.Canceled);

        // Decrease creator reputation
        IReputationManager repManager = platform.reputationManager();
        repManager.decreaseReputation(creator, 200); // -200 reputation points
    }

    // Request additional funding
    function requestAdditionalFunding(uint256 amount, string calldata reason)
        external
        onlyCreator
        inState(CampaignState.Implementing)
    {
        require(amount > 0, "Invalid amount");

        IDAOGovernance dao = platform.daoGovernance();
        bytes memory callData =
            abi.encodeWithSignature("approveAdditionalFunding(address,uint256)", address(this), amount);
        uint256 votingId = dao.createVoting(address(this), callData, 3 days);

        fundingRequests.push(FundingRequest({amount: amount, reason: reason, votingId: votingId, approved: false}));

        emit AdditionalFundingRequested(amount, reason, votingId);
    }

    // Process approved additional funding
    function processAdditionalFunding(uint256 fundingRequestIndex) external {
        require(fundingRequestIndex < fundingRequests.length, "Invalid index");
        FundingRequest storage request = fundingRequests[fundingRequestIndex];
        require(!request.approved, "Already processed");

        IDAOGovernance dao = platform.daoGovernance();
        (bool approved,) = dao.getVotingResult(request.votingId);

        if (approved) {
            request.approved = true;
            targetAmount += request.amount;
            // The contract moves back to fundraising state specifically for this amount
            state = CampaignState.Fundraising;
            emit CampaignStateChanged(CampaignState.Implementing, CampaignState.Fundraising);

            // Set a short fundraising period for additional funding
            deadline = block.timestamp + 7 days;
        }
    }

    // View functions
    function getState() external view override returns (CampaignState) {
        return state;
    }

    function getMilestoneCount() external view override returns (uint256) {
        return milestones.length;
    }

    function getMilestone(uint256 index) external view override returns (Milestone memory) {
        require(index < milestones.length, "Invalid index");
        return milestones[index];
    }

    function getContributorsCount() external view returns (uint256) {
        return contributors.length;
    }

    function getFundingRequestsCount() external view returns (uint256) {
        return fundingRequests.length;
    }
}
