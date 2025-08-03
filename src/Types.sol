pragma solidity ^0.8.20;

enum MilestoneState {
    Pending,
    InProgress,
    Approved,
    Rejected,
    Completed
}

struct Milestone {
    string description;
    uint256 amount;
    uint256 startTime;
    uint256 endTime;
    bytes evidence;
    MilestoneState state;
}
