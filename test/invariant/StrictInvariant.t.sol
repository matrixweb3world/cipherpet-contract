// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {CipherPetCore} from "../../src/CipherPetCore.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {MockUSDT} from "../MockUSDT.sol";

/// @title StrictHandler · 严格档 invariant handler
/// @dev   - 5 个 actor，全部已 summon
///        - 所有写入函数前置 check 完备：合法路径 0 revert（适配 fail_on_revert=true）
///        - donateUSDT 模拟外部 transfer 进合约，验证 surplus 健康度
contract StrictHandler is Test {
    CipherPetCore public core;
    MockUSDT public usdt;
    address[5] public actors;

    uint256 public sumPayoutExpected; // 跨 challenge 累计 2*amount

    uint128 internal constant DEPOSIT_BOUND = 1e24; // 单笔上限：留足 head-room 不撞 uint128
    uint128 internal constant CAP = type(uint128).max / 2;

    constructor(CipherPetCore _core, MockUSDT _usdt) {
        core = _core;
        usdt = _usdt;
        for (uint160 i = 1; i <= 5; i++) {
            address a = address(uint160(0x1000 + i));
            actors[i - 1] = a;
            usdt.mint(a, 1e30);
            vm.prank(a);
            usdt.approve(address(core), type(uint256).max);
            vm.prank(a);
            core.summon(uint8(i % 8), "", "");
        }
    }

    function deposit(uint256 actorSeed, uint128 amount) external {
        address a = actors[actorSeed % 5];

        uint256 walletU = usdt.balanceOf(a);
        if (walletU == 0) {
            usdt.mint(a, 1e30);
            walletU = 1e30;
        }
        uint128 wallet = walletU > type(uint128).max ? type(uint128).max : uint128(walletU);

        uint128 remain = type(uint128).max - core.totalVaultLocked();
        uint128 maxA = wallet < remain ? wallet : remain;
        if (maxA > DEPOSIT_BOUND) maxA = DEPOSIT_BOUND;
        if (maxA < 1) return;

        amount = uint128(bound(amount, 1, maxA));
        vm.prank(a);
        core.deposit(amount);
    }

    function withdraw(uint256 actorSeed, uint128 amount) external {
        address a = actors[actorSeed % 5];
        uint128 bal = core.getBalance(a);
        if (bal == 0) return;
        amount = uint128(bound(amount, 1, bal));
        vm.prank(a);
        core.withdraw(amount);
    }

    function challenge(uint256 cSeed, uint256 dSeed, uint128 amount) external {
        address ch = actors[cSeed % 5];
        uint256 dIdx = dSeed % 5;
        address d = actors[dIdx];
        if (ch == d) {
            // dIdx ∈ [0,4]，+1 不溢出
            d = actors[(dIdx + 1) % 5];
            if (ch == d) return;
        }

        uint128 minS = core.MIN_STAKE_PER_BATTLE();
        uint128 cBal = core.getBalance(ch);
        uint128 dBal = core.getBalance(d);
        uint128 maxAmt = cBal < dBal ? cBal : dBal;
        if (maxAmt > CAP) maxAmt = CAP;
        if (maxAmt < minS) return;

        amount = uint128(bound(amount, minS, maxAmt));
        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 1);
        vm.prank(ch);
        core.challenge(d, amount);

        sumPayoutExpected += 2 * uint256(amount);
    }

    /// 模拟外部直接 transfer USDT 进合约（生成 surplus）
    function donateUSDT(uint128 amount) external {
        amount = uint128(bound(amount, 1, 1e24));
        usdt.mint(address(core), amount);
    }
}

/// @title StrictInvariantTest · INV-1 ~ INV-12（适配 fail_on_revert 通用）
contract StrictInvariantTest is Test {
    CipherPetCore internal core;
    MockUSDT internal usdt;
    StrictHandler internal handler;

    function setUp() public {
        usdt = new MockUSDT();
        core = new CipherPetCore(address(usdt));
        handler = new StrictHandler(core, usdt);
        targetContract(address(handler));
    }

    /// INV-1（强等式）: totalVaultLocked == Σ _vaults[actor].balance
    function invariant_INV_01_TotalLockedEqualsSumOfVaults() public view {
        uint256 sum;
        for (uint256 i = 0; i < 5; i++) {
            sum += core.getBalance(handler.actors(i));
        }
        assertEq(uint256(core.totalVaultLocked()), sum, "INV-1: totalVaultLocked != sum(vaults)");
    }

    /// INV-2: heldUSDT ≥ totalVaultLocked
    function invariant_INV_02_HeldGteLocked() public view {
        assertGe(
            usdt.balanceOf(address(core)),
            uint256(core.totalVaultLocked()),
            "INV-2: held < locked"
        );
    }

    /// INV-3: surplus ≥ 0
    function invariant_INV_03_SurplusNonNegative() public view {
        (uint256 held, uint128 locked, uint256 surplus) = core.getPoolStatus();
        // surplus 是 uint256，本质 ≥ 0；显式断言 held - locked 与 surplus 一致
        if (held >= uint256(locked)) {
            assertEq(surplus, held - uint256(locked), "INV-3: surplus math");
        } else {
            assertEq(surplus, 0, "INV-3: held < locked sentinel");
        }
    }

    /// INV-8: totalSummoned == handler 设置的固定 5
    function invariant_INV_08_SummonedCountStable() public view {
        assertEq(core.totalSummoned(), 5, "INV-8: summoned count drift");
    }

    /// INV-9: nextBattleId == totalBattles
    function invariant_INV_09_BattleIdEqualsTotal() public view {
        assertEq(core.nextBattleId(), core.totalBattles(), "INV-9: counter drift");
    }

    /// INV-10: totalVolume == Σ 2*amount（与 handler 期望一致）
    function invariant_INV_10_VolumeMatchesPayout() public view {
        assertEq(
            core.totalVolume(),
            handler.sumPayoutExpected(),
            "INV-10: volume drift"
        );
    }

    /// INV-11: 未召唤地址的 vault 必须为 0（用陌生地址抽样）
    function invariant_INV_11_NoBalanceWithoutSummon() public view {
        assertEq(core.getBalance(address(0xDEAD)), 0);
        assertEq(core.getBalance(address(0xBEEF)), 0);
        assertEq(core.getBalance(address(0x0)), 0);
    }

    /// INV-12: Soulbound —— 5 个 actor 的 ERC-721 owner 永远是自己
    function invariant_INV_12_SoulboundOwnership() public view {
        for (uint256 i = 0; i < 5; i++) {
            address a = handler.actors(i);
            uint256 tid = core.petTokenId(a);
            assertEq(core.ownerOf(tid), a, "INV-12: soulbound owner moved");
        }
    }
}
