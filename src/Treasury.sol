// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces.sol";
import "./CharityPlatform.sol";

contract Treasury is AccessControl, ReentrancyGuard {
    CharityPlatform public platform;

    // Revenue tracking
    uint256 public totalFeesCollected;
    uint256 public totalFeesWithdrawn;

    // Events
    event FeesReceived(uint256 amount);
    event FeesWithdrawn(address recipient, uint256 amount);

    constructor(address _platform) {
        platform = CharityPlatform(_platform);
        _grantRole(DEFAULT_ADMIN_ROLE, _platform);
    }

    modifier onlyAdmin() {
        require(platform.hasRole(platform.ADMIN_ROLE(), msg.sender), "Only admin");
        _;
    }

    // Receive platform fees
    receive() external payable {
        totalFeesCollected += msg.value;
        emit FeesReceived(msg.value);
    }

    // Admin can withdraw fees
    function withdrawFees(address payable recipient, uint256 amount) external onlyAdmin nonReentrant {
        require(recipient != address(0), "Invalid recipient");
        require(amount <= getAvailableFees(), "Insufficient funds");

        totalFeesWithdrawn += amount;
        recipient.transfer(amount);

        emit FeesWithdrawn(recipient, amount);
    }

    // View functions
    function getAvailableFees() public view returns (uint256) {
        return totalFeesCollected - totalFeesWithdrawn;
    }
}
