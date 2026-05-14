// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";

/// @title F-* · 派生不变量 fuzz 测试
contract DerivedFuzzTest is CipherTestBase {
    uint128 internal constant CAP = type(uint128).max / 2;
    uint128 internal constant SAFE_BOUND = 1e30; // ≪ uint128.max，留足 head-room

    function setUp() public {
        _deploy();
        _giveAndApprove(ALICE, type(uint256).max / 2);
        _giveAndApprove(BOB, type(uint256).max / 2);
        _summon(ALICE, 0);
        _summon(BOB, 1);
    }

    /// F-DEP: deposit Δlocked == +amount
    function testFuzz_DEP_DeltaLockedEqualsAmount(uint128 amount) public {
        amount = uint128(bound(amount, 1, SAFE_BOUND));
        uint128 before = core.totalVaultLocked();
        vm.prank(ALICE);
        core.deposit(amount);
        assertEq(core.totalVaultLocked(), before + amount);
    }

    /// F-WD: withdraw Δlocked == -amount
    function testFuzz_WD_DeltaLockedEqualsNegAmount(uint128 amount) public {
        amount = uint128(bound(amount, 1, SAFE_BOUND));
        vm.prank(ALICE);
        core.deposit(amount);
        uint128 before = core.totalVaultLocked();
        vm.prank(ALICE);
        core.withdraw(amount);
        assertEq(core.totalVaultLocked(), before - amount);
    }

    /// F-CHL: challenge Δlocked == 0
    function testFuzz_CHL_DeltaLockedZero(uint128 amount) public {
        amount = uint128(bound(amount, core.MIN_STAKE_PER_BATTLE(), SAFE_BOUND));
        vm.prank(ALICE);
        core.deposit(amount);
        vm.prank(BOB);
        core.deposit(amount);

        uint128 lockedBefore = core.totalVaultLocked();

        // 随时间漂移避免相同 seed
        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 1);

        vm.prank(BOB);
        core.challenge(ALICE, amount);

        assertEq(core.totalVaultLocked(), lockedBefore);
    }

    /// F-CHL-BAL: challenge Δ(USDT.balanceOf(core)) == 0
    function testFuzz_CHL_DeltaUSDTBalanceZero(uint128 amount) public {
        amount = uint128(bound(amount, core.MIN_STAKE_PER_BATTLE(), SAFE_BOUND));
        vm.prank(ALICE);
        core.deposit(amount);
        vm.prank(BOB);
        core.deposit(amount);

        uint256 heldBefore = usdt.balanceOf(address(core));

        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 1);
        vm.prank(BOB);
        core.challenge(ALICE, amount);

        assertEq(usdt.balanceOf(address(core)), heldBefore);
    }

    /// F-CAP-OUT: amount > CAP 一定 revert
    function testFuzz_CAP_OUT_AboveCapAlwaysReverts(uint128 over) public {
        over = uint128(bound(over, uint256(CAP) + 1, type(uint128).max));
        vm.prank(ALICE);
        core.deposit(SAFE_BOUND);
        vm.prank(BOB);
        core.deposit(SAFE_BOUND);

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, over, CAP));
        vm.prank(BOB);
        core.challenge(ALICE, over);
    }

    /// F-CAP-IN: amount ∈ [MIN, CAP] 范围内不会因 cap 而 revert
    /// 这里只验证小额场景；超大额受限于双方 vault 必须 ≥ amount，被 SAFE_BOUND 兜底
    function testFuzz_CAP_IN_AtSafeRangeNeverReverts(uint128 amount) public {
        amount = uint128(bound(amount, core.MIN_STAKE_PER_BATTLE(), SAFE_BOUND));
        vm.prank(ALICE);
        core.deposit(amount);
        vm.prank(BOB);
        core.deposit(amount);

        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 1);
        vm.prank(BOB);
        address winner = core.challenge(ALICE, amount);
        assertTrue(winner == ALICE || winner == BOB);
    }

    /// F-WIN: winner ∈ {challenger, defender}
    function testFuzz_WIN_WinnerInBothParties(uint128 amount, uint64 timeJump) public {
        amount = uint128(bound(amount, core.MIN_STAKE_PER_BATTLE(), SAFE_BOUND));
        vm.prank(ALICE);
        core.deposit(amount);
        vm.prank(BOB);
        core.deposit(amount);

        vm.roll(block.number + 1);
        vm.warp(block.timestamp + uint256(timeJump) + 1);

        vm.prank(BOB);
        address winner = core.challenge(ALICE, amount);
        assertTrue(winner == ALICE || winner == BOB);
        assertTrue(winner != address(0));
    }
}
