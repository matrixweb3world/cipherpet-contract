// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";

/// @title T-POOL-* · getPoolStatus 健康度视图
contract PoolStatusTest is CipherTestBase {
    function setUp() public {
        _deploy();
    }

    /// T-POOL-01: 部署后 (0, 0, 0)
    function test_POOL_01_InitialZero() public view {
        (uint256 held, uint128 locked, uint256 surplus) = core.getPoolStatus();
        assertEq(held, 0);
        assertEq(locked, 0);
        assertEq(surplus, 0);
    }

    /// T-POOL-02: deposit 后 (locked, locked, 0)
    function test_POOL_02_AfterDeposit() public {
        _summonAndFund(ALICE, 0, 100 * ONE_USDT, 5 * ONE_USDT);
        (uint256 held, uint128 locked, uint256 surplus) = core.getPoolStatus();
        assertEq(held, 5 * ONE_USDT);
        assertEq(locked, 5 * ONE_USDT);
        assertEq(surplus, 0);
    }

    /// T-POOL-03: 直接给合约转 USDT 后 surplus 正确
    function test_POOL_03_WithSurplus() public {
        _summonAndFund(ALICE, 0, 100 * ONE_USDT, 5 * ONE_USDT);
        // 任意人直接铸 3 USDT 到合约（MockUSDT 开放 mint），模拟外部 transfer
        usdt.mint(address(core), 3 * ONE_USDT);

        (uint256 held, uint128 locked, uint256 surplus) = core.getPoolStatus();
        assertEq(held, 8 * ONE_USDT);
        assertEq(locked, 5 * ONE_USDT);
        assertEq(surplus, 3 * ONE_USDT);
    }

    /// T-POOL-04: surplus 不可被任何 public 路径提走
    function test_POOL_04_SurplusUnreachable() public {
        _summonAndFund(ALICE, 0, 100 * ONE_USDT, 5 * ONE_USDT);
        _summonAndFund(BOB, 1, 100 * ONE_USDT, 5 * ONE_USDT);
        usdt.mint(address(core), 3 * ONE_USDT);

        uint256 surplusBefore;
        (, , surplusBefore) = core.getPoolStatus();
        assertEq(surplusBefore, 3 * ONE_USDT);

        // 走所有写入路径
        vm.prank(ALICE);
        core.deposit(ONE_USDT);
        vm.prank(BOB);
        core.deposit(ONE_USDT);
        vm.prank(ALICE);
        core.withdraw(ONE_USDT);
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        (uint256 held, uint128 locked, uint256 surplusAfter) = core.getPoolStatus();
        assertEq(held - uint256(locked), surplusBefore);
        assertEq(surplusAfter, surplusBefore, "surplus must remain unchanged");
    }

    /// T-POOL-05: challenge 前后 lockedUSDT 不变
    function test_POOL_05_ChallengeLockedUnchanged() public {
        _summonAndFund(ALICE, 0, 100 * ONE_USDT, TEN_USDT);
        _summonAndFund(BOB, 1, 100 * ONE_USDT, TEN_USDT);

        (, uint128 lockedBefore, ) = core.getPoolStatus();

        vm.prank(BOB);
        core.challenge(ALICE, 2 * ONE_USDT);

        (, uint128 lockedAfter, ) = core.getPoolStatus();
        assertEq(lockedAfter, lockedBefore);
    }

    /// T-POOL-06: 任意复合操作序列后 heldUSDT ≥ lockedUSDT
    function test_POOL_06_HeldAlwaysGteLocked() public {
        _summonAndFund(ALICE, 0, 100 * ONE_USDT, 0);
        _summonAndFund(BOB, 1, 100 * ONE_USDT, 0);
        _summonAndFund(CAROL, 2, 100 * ONE_USDT, 0);

        // 长链路操作
        vm.prank(ALICE);
        core.deposit(50 * ONE_USDT);
        _assertHealthy();

        vm.prank(BOB);
        core.deposit(30 * ONE_USDT);
        _assertHealthy();

        vm.prank(CAROL);
        core.deposit(20 * ONE_USDT);
        _assertHealthy();

        vm.prank(ALICE);
        core.withdraw(10 * ONE_USDT);
        _assertHealthy();

        vm.prank(BOB);
        core.challenge(ALICE, 5 * ONE_USDT);
        _assertHealthy();

        vm.prank(CAROL);
        core.challenge(BOB, 3 * ONE_USDT);
        _assertHealthy();

        // 外部注资
        usdt.mint(address(core), 100 * ONE_USDT);
        _assertHealthy();

        uint128 aliceBalanceBeforeWithdraw = core.getBalance(ALICE);
        vm.prank(ALICE);
        core.withdraw(aliceBalanceBeforeWithdraw);
        _assertHealthy();
    }

    function _assertHealthy() internal view {
        (uint256 held, uint128 locked, ) = core.getPoolStatus();
        assertGe(held, uint256(locked), "held >= locked");
    }
}
