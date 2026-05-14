// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {CipherPetCore} from "../../src/CipherPetCore.sol";

/// @title T-VIEW-* · 补齐 view 函数覆盖（getWinRate / getUserBattleIds / getRecentBattles / stakeToken / getChallengeableTargets 分页）
contract ViewsTest is CipherTestBase {
    function setUp() public {
        _deploy();
        _summonAndFund(ALICE, 0, K_USDT, TEN_USDT);
        _summonAndFund(BOB, 1, K_USDT, TEN_USDT);
        _summonAndFund(CAROL, 2, K_USDT, TEN_USDT);
    }

    /// V-01: getWinRate 含战绩分支 (total > 0)
    function test_VIEW_GetWinRate_WithBattles() public {
        _grindWinner(BOB, ALICE, ONE_USDT, true); // BOB 必胜
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        assertEq(core.getWinRate(BOB), 100, "BOB 1 win / 0 loss = 100%");
        assertEq(core.getWinRate(ALICE), 0, "ALICE 0 win / 1 loss = 0%");
    }

    /// V-02: getUserBattleIds 返回完整 ID 列表
    function test_VIEW_GetUserBattleIds() public {
        // 3 场 BOB→ALICE
        for (uint256 i = 0; i < 3; i++) {
            vm.roll(block.number + 1);
            vm.warp(block.timestamp + 1);
            // 补 ALICE vault 防止耗尽
            if (core.getBalance(ALICE) < ONE_USDT) {
                vm.prank(ALICE);
                core.deposit(TEN_USDT);
            }
            if (core.getBalance(BOB) < ONE_USDT) {
                vm.prank(BOB);
                core.deposit(TEN_USDT);
            }
            vm.prank(BOB);
            core.challenge(ALICE, ONE_USDT);
        }

        uint256[] memory ids = core.getUserBattleIds(BOB);
        assertEq(ids.length, 3);
        assertEq(ids[0], 1);
        assertEq(ids[1], 2);
        assertEq(ids[2], 3);
    }

    /// V-03: getRecentBattles 空 + 越界 offset
    function test_VIEW_GetRecentBattles_EmptyAndOOB() public view {
        // 部署后无 battle
        ICipherPetCore.BattleLog[] memory empty = core.getRecentBattles(0, 10);
        assertEq(empty.length, 0);
    }

    /// V-04: getRecentBattles 分页（最新在前）
    function test_VIEW_GetRecentBattles_Pagination() public {
        for (uint256 i = 0; i < 5; i++) {
            vm.roll(block.number + 1);
            vm.warp(block.timestamp + 1);
            if (core.getBalance(ALICE) < ONE_USDT) {
                vm.prank(ALICE);
                core.deposit(TEN_USDT);
            }
            if (core.getBalance(BOB) < ONE_USDT) {
                vm.prank(BOB);
                core.deposit(TEN_USDT);
            }
            vm.prank(BOB);
            core.challenge(ALICE, ONE_USDT);
        }

        ICipherPetCore.BattleLog[] memory p1 = core.getRecentBattles(0, 3);
        assertEq(p1.length, 3);
        assertEq(p1[0].id, 5);
        assertEq(p1[1].id, 4);
        assertEq(p1[2].id, 2 + 1);

        ICipherPetCore.BattleLog[] memory p2 = core.getRecentBattles(3, 10);
        assertEq(p2.length, 2);
        assertEq(p2[0].id, 2);
        assertEq(p2[1].id, 1);

        // offset >= nextBattleId 返回空
        ICipherPetCore.BattleLog[] memory oob = core.getRecentBattles(99, 10);
        assertEq(oob.length, 0);
    }

    /// V-05: stakeToken() view
    function test_VIEW_StakeToken() public view {
        assertEq(core.stakeToken(), address(usdt));
    }

    /// V-06: getChallengeableTargets 触发 offset 分页（skipped 分支）
    function test_VIEW_GetChallengeableTargets_Offset() public {
        // 3 个都已 fund TEN_USDT vault；BOB 视角下排除自己 → ALICE / CAROL 两个候选
        vm.prank(BOB);
        address[] memory p1 = core.getChallengeableTargets(ONE_USDT, 0, 1);
        assertEq(p1.length, 1);

        vm.prank(BOB);
        address[] memory p2 = core.getChallengeableTargets(ONE_USDT, 1, 1);
        assertEq(p2.length, 1);
        assertTrue(p1[0] != p2[0], "paginated results must differ");
    }

    /// V-07: getChallengeableTargets myStake 过滤（vault 不足者剔除）
    function test_VIEW_GetChallengeableTargets_Filter() public {
        // ALICE / BOB / CAROL 各 vault = TEN_USDT；查 100 USDT 阈值无人达标
        vm.prank(BOB);
        address[] memory none = core.getChallengeableTargets(HUNDRED_USDT, 0, 10);
        assertEq(none.length, 0);
    }

    /// V-08: getUserBattles offset >= len 早返回
    function test_VIEW_GetUserBattles_OffsetBeyondLen() public view {
        ICipherPetCore.BattleLog[] memory none = core.getUserBattles(ALICE, 100, 10);
        assertEq(none.length, 0);
    }

    /// V-09: getRarity 在 totalSummoned == 0 时返回 0
    function test_VIEW_GetRarity_NoSummoned() public {
        // 重新部署一个干净的 core
        _deploy();
        assertEq(core.getRarity(0), 0);
        assertEq(core.getRarity(7), 0);
    }
}

/// @dev 构造函数 _stakeToken == 0 revert 分支 + withdraw(0) revert 分支
contract EdgeBranchTest is CipherTestBase {
    function test_CTOR_RevertOnZeroToken() public {
        vm.expectRevert(ICipherPetCore.InvalidTokenAddress.selector);
        new CipherPetCore(address(0));
    }

    function test_Withdraw_RevertOnZero() public {
        _deploy();
        _summonAndFund(ALICE, 0, K_USDT, TEN_USDT);
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, 0, 1));
        vm.prank(ALICE);
        core.withdraw(0);
    }
}
