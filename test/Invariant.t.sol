// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {CipherPetCore} from "../src/CipherPetCore.sol";
import {ICipherPetCore} from "../src/ICipherPetCore.sol";
import {MockUSDT} from "./MockUSDT.sol";

/// @title VaultSolvency Invariant
/// @notice 不变量：合约持有的 USDT >= 所有 vault 余额之和
///         这保证合约任何时刻都能兑付所有用户的 withdraw 请求
contract Handler is Test {
    CipherPetCore public core;
    MockUSDT public usdt;
    address[] public actors;

    uint256 public totalDeposited;
    uint256 public totalWithdrawn;

    constructor(CipherPetCore _core, MockUSDT _usdt) {
        core = _core;
        usdt = _usdt;

        // 创建 5 个 actor
        for (uint256 i = 1; i <= 5; i++) {
            address actor = address(uint160(0x1000 + i));
            actors.push(actor);
            usdt.mint(actor, 100_000e6);
            vm.prank(actor);
            usdt.approve(address(core), type(uint256).max);
            vm.prank(actor);
            core.summon(uint8(i % 8), "", "");
        }
    }

    function _pickActor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function deposit(uint256 seed, uint128 amount) external {
        // v2: 无 VAULT_CAP，给 fuzz 一个合理上限 (1e12 ≈ 1M USDT) 避免 uint128 溢出
        address a = _pickActor(seed);
        amount = uint128(bound(amount, 1, 1e12));
        vm.prank(a);
        core.deposit(amount);
        totalDeposited += amount;
    }

    function withdraw(uint256 seed, uint128 amount) external {
        address a = _pickActor(seed);
        uint128 bal = core.getBalance(a);
        if (bal == 0) return;
        amount = uint128(bound(amount, 1, bal));
        vm.prank(a);
        core.withdraw(amount);
        totalWithdrawn += amount;
    }

    function challenge(uint256 chSeed, uint256 dSeed, uint128 amount) external {
        address ch = _pickActor(chSeed);
        address d = _pickActor(dSeed);
        if (ch == d) return;
        // v3: 对称扣 vault，双方 vault 都需 ≥ amount，否则跳过
        amount = uint128(bound(amount, core.MIN_STAKE_PER_BATTLE(), 1e10));
        if (core.getBalance(ch) < amount) return;
        if (core.getBalance(d) < amount) return;

        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 1);

        vm.prank(ch);
        core.challenge(d, amount);
    }
}

contract InvariantTest is Test {
    CipherPetCore internal core;
    MockUSDT internal usdt;
    Handler internal handler;

    function setUp() public {
        usdt = new MockUSDT();
        core = new CipherPetCore(address(usdt));
        handler = new Handler(core, usdt);

        // 只让 invariant runner 调 handler
        targetContract(address(handler));
    }

    /// @notice 全局偿付能力不变量：合约 USDT 余额 >= 所有 vault 之和
    function invariant_VaultSolvency() public view {
        uint256 contractBal = usdt.balanceOf(address(core));
        uint256 totalVaults;
        // Handler 创建的 5 个 actor 固定
        for (uint256 i = 0; i < 5; i++) {
            totalVaults += core.getBalance(handler.actors(i));
        }
        assertGe(contractBal, totalVaults, "contract underfunded vs vaults");
    }

    /// @notice v3 资金池计数器一致性：totalVaultLocked == sum(vault.balance)
    function invariant_TotalVaultLockedMatchesSum() public view {
        uint256 sumBalances;
        for (uint256 i = 0; i < 5; i++) {
            sumBalances += core.getBalance(handler.actors(i));
        }
        assertEq(uint256(core.totalVaultLocked()), sumBalances, "totalVaultLocked drift");
    }

    /// @notice v3 资金池守恒：合约持仓 >= totalVaultLocked（差额为意外转入的 surplus）
    function invariant_HeldGECounter() public view {
        assertGe(
            usdt.balanceOf(address(core)),
            uint256(core.totalVaultLocked()),
            "contract held < locked counter"
        );
    }

    /// @notice totalSummoned 永远是 5（Handler 设置的固定数）
    function invariant_TotalSummonedStable() public view {
        assertEq(core.totalSummoned(), 5, "summoned count should never change after setup");
    }
}
