// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title MockUSDT — 测试和 demo 用的 USDT 替身（6 decimals，开放 mint）
contract MockUSDT is ERC20 {
    constructor() ERC20("Mock Tether USD", "USDT") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    /// @notice 任何人都可以铸造给任何人（仅测试 / demo 用，**不要在 mainnet 用**）
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
