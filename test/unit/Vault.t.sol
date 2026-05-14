// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";

/// @title T-LOCK-* · 资金池实时记账测试（Δ1 / Δ2 / Δ3）
contract VaultTest is CipherTestBase {
    function setUp() public {
        _deploy();
        _giveAndApprove(ALICE, 10_000e6);
        _giveAndApprove(BOB, 10_000e6);
        _giveAndApprove(CAROL, 10_000e6);
        _summon(ALICE, 0);
        _summon(BOB, 1);
        _summon(CAROL, 2);
    }

    /// T-LOCK-01: deposit 后 totalVaultLocked == amount
    function test_LOCK_01_DepositUpdatesTotalLocked() public {
        assertEq(core.totalVaultLocked(), 0);
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        assertEq(core.totalVaultLocked(), 5 * ONE_USDT);
        assertEq(core.getBalance(ALICE), 5 * ONE_USDT);
    }

    /// T-LOCK-02: withdraw 同步扣减
    function test_LOCK_02_WithdrawUpdatesTotalLocked() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        vm.prank(ALICE);
        core.withdraw(3 * ONE_USDT);
        assertEq(core.totalVaultLocked(), 2 * ONE_USDT);
        assertEq(core.getBalance(ALICE), 2 * ONE_USDT);
    }

    /// T-LOCK-03: 多用户累加 / INV-1 单点验证
    function test_LOCK_03_MultiUserSumsCorrectly() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        vm.prank(BOB);
        core.deposit(7 * ONE_USDT);
        vm.prank(CAROL);
        core.deposit(11 * ONE_USDT);

        uint128 expected = 23 * ONE_USDT;
        assertEq(core.totalVaultLocked(), expected);
        assertEq(
            core.getBalance(ALICE) + core.getBalance(BOB) + core.getBalance(CAROL),
            expected
        );
    }

    /// T-LOCK-04: withdraw 至 0 不下溢
    function test_LOCK_04_WithdrawDownToZero() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        vm.prank(ALICE);
        core.withdraw(5 * ONE_USDT);
        assertEq(core.totalVaultLocked(), 0);
        assertEq(core.getBalance(ALICE), 0);
    }

    /// T-LOCK-05: deposit(0) revert 时 totalVaultLocked 不变
    function test_LOCK_05_DepositZeroPreservesLocked() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        uint128 before = core.totalVaultLocked();

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, 0, 1));
        vm.prank(ALICE);
        core.deposit(0);

        assertEq(core.totalVaultLocked(), before);
    }

    /// T-LOCK-06: withdraw 余额不足 revert 时 totalVaultLocked 不变
    function test_LOCK_06_WithdrawInsufficientPreservesLocked() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        uint128 before = core.totalVaultLocked();

        vm.expectRevert(
            abi.encodeWithSelector(
                ICipherPetCore.InsufficientVaultBalance.selector,
                5 * ONE_USDT,
                10 * ONE_USDT
            )
        );
        vm.prank(ALICE);
        core.withdraw(10 * ONE_USDT);

        assertEq(core.totalVaultLocked(), before);
    }

    /// 额外: deposit 不允许未召唤用户
    function test_LOCK_extra_DepositRequiresSummon() public {
        address eve = address(0xE5E);
        _giveAndApprove(eve, 100 * ONE_USDT);

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, eve));
        vm.prank(eve);
        core.deposit(ONE_USDT);
        assertEq(core.totalVaultLocked(), 0);
    }

    /// 额外: deposit/withdraw 链上 USDT 余额跟 locked 同步
    function test_LOCK_extra_HeldUSDTTracksLocked() public {
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);
        assertEq(usdt.balanceOf(address(core)), core.totalVaultLocked());

        vm.prank(BOB);
        core.deposit(3 * ONE_USDT);
        assertEq(usdt.balanceOf(address(core)), core.totalVaultLocked());

        vm.prank(ALICE);
        core.withdraw(2 * ONE_USDT);
        assertEq(usdt.balanceOf(address(core)), core.totalVaultLocked());
    }
}
