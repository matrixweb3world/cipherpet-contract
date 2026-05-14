// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {CipherPetCore} from "../../src/CipherPetCore.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title G7 · MainnetFork · 在 XLayer mainnet 真实 USD₮0 上跑 e2e
/// @dev   仅当 XLAYER_RPC_URL 环境变量存在且能连通时执行；
///        否则全部测试 vm.skip 跳过（CI 默认不强制）。
///        验收目标：
///          1. 真实 USD₮0 不存在 fee-on-transfer / rebase（balance 精确匹配）
///          2. challenge 前后合约 USDT balance 严格守恒
///          3. INV-1 / INV-2 在真实 token 上仍 hold
///          4. 多场连续 challenge 不会破坏资金池
contract MainnetForkTest is Test {
    address internal constant XLAYER_USDT = 0x779Ded0c9e1022225f8E0630b35a9b54bE713736;
    uint256 internal constant XLAYER_CHAIN_ID = 196;

    CipherPetCore internal core;
    IERC20 internal usdt;

    address internal alice = address(0xA11CEF0);
    address internal bob = address(0xB0BF0);
    address internal carol = address(0xCA101F0);

    uint128 internal constant ONE_USDT = 1e6;
    uint128 internal constant SEED_AMOUNT = 1_000 * ONE_USDT;

    bool internal forkReady;

    function setUp() public {
        string memory rpc;
        try vm.envString("XLAYER_RPC_URL") returns (string memory r) {
            rpc = r;
        } catch {
            forkReady = false;
            return;
        }
        if (bytes(rpc).length == 0) {
            forkReady = false;
            return;
        }

        try vm.createSelectFork(rpc) {
            if (block.chainid != XLAYER_CHAIN_ID) {
                forkReady = false;
                return;
            }
            forkReady = true;
        } catch {
            forkReady = false;
            return;
        }

        usdt = IERC20(XLAYER_USDT);
        core = new CipherPetCore(XLAYER_USDT);

        // 通过 deal 写入真实 USDT 余额（StdCheats）
        deal(XLAYER_USDT, alice, SEED_AMOUNT);
        deal(XLAYER_USDT, bob, SEED_AMOUNT);
        deal(XLAYER_USDT, carol, SEED_AMOUNT);

        // 校验 deal 是否生效（USD₮0 若为 proxy / 自定义 slot，可能失败）
        if (usdt.balanceOf(alice) != SEED_AMOUNT) {
            forkReady = false;
            return;
        }

        vm.prank(alice);
        usdt.approve(address(core), type(uint256).max);
        vm.prank(bob);
        usdt.approve(address(core), type(uint256).max);
        vm.prank(carol);
        usdt.approve(address(core), type(uint256).max);
    }

    modifier onlyOnFork() {
        if (!forkReady) {
            vm.skip(true);
            return;
        }
        _;
    }

    // =====================================================================
    //                          FORK E2E
    // =====================================================================

    /// FORK-01: deposit / withdraw 在真实 USDT 上精确无费
    function test_FORK_01_DepositWithdraw_NoFee() public onlyOnFork {
        vm.prank(alice);
        core.summon(0, "alice-fork", "G7");

        uint256 walletBefore = usdt.balanceOf(alice);
        uint256 coreBefore = usdt.balanceOf(address(core));

        vm.prank(alice);
        core.deposit(100 * ONE_USDT);

        assertEq(
            usdt.balanceOf(alice),
            walletBefore - 100 * ONE_USDT,
            "real USDT charged fee on transferFrom"
        );
        assertEq(
            usdt.balanceOf(address(core)),
            coreBefore + 100 * ONE_USDT,
            "core did not receive full amount"
        );
        assertEq(core.getBalance(alice), 100 * ONE_USDT);
        assertEq(core.totalVaultLocked(), 100 * ONE_USDT);

        // withdraw 一半
        vm.prank(alice);
        core.withdraw(60 * ONE_USDT);

        assertEq(usdt.balanceOf(alice), walletBefore - 40 * ONE_USDT, "withdraw fee detected");
        assertEq(core.getBalance(alice), 40 * ONE_USDT);
        assertEq(core.totalVaultLocked(), 40 * ONE_USDT);
    }

    /// FORK-02: 单笔 challenge 前后合约 USDT 严格守恒（v3 0 外部调用）
    function test_FORK_02_ChallengePreservesUSDT() public onlyOnFork {
        vm.prank(alice);
        core.summon(0, "alice-fork", "");
        vm.prank(bob);
        core.summon(1, "bob-fork", "");

        vm.prank(alice);
        core.deposit(500 * ONE_USDT);
        vm.prank(bob);
        core.deposit(500 * ONE_USDT);

        uint256 coreHeldBefore = usdt.balanceOf(address(core));
        uint128 lockedBefore = core.totalVaultLocked();
        uint256 aliceWalletBefore = usdt.balanceOf(alice);
        uint256 bobWalletBefore = usdt.balanceOf(bob);

        vm.prank(bob);
        address winner = core.challenge(alice, 50 * ONE_USDT);

        // 合约持仓恒等
        assertEq(usdt.balanceOf(address(core)), coreHeldBefore, "challenge moved core USDT");
        // 锁仓恒等
        assertEq(core.totalVaultLocked(), lockedBefore, "totalVaultLocked drifted");
        // 双方钱包恒等（v3 不碰钱包）
        assertEq(usdt.balanceOf(alice), aliceWalletBefore);
        assertEq(usdt.balanceOf(bob), bobWalletBefore);
        assertTrue(winner == alice || winner == bob);
    }

    /// FORK-03: 10 场连续 challenge 后 INV-1 / INV-2 仍 hold
    function test_FORK_03_ManyChallengesInvariantsHold() public onlyOnFork {
        vm.prank(alice);
        core.summon(0, "a", "");
        vm.prank(bob);
        core.summon(1, "b", "");

        vm.prank(alice);
        core.deposit(500 * ONE_USDT);
        vm.prank(bob);
        core.deposit(500 * ONE_USDT);

        for (uint256 i = 0; i < 10; i++) {
            // Fork 模式下不 vm.roll（避免 fetch 不存在 block）；
            // 只 vm.warp + battleId 自增即可让 seed 充分变化
            vm.warp(block.timestamp + 12);

            // 任一侧不足则补足
            if (core.getBalance(alice) < 10 * ONE_USDT) {
                vm.prank(alice);
                core.deposit(100 * ONE_USDT);
            }
            if (core.getBalance(bob) < 10 * ONE_USDT) {
                vm.prank(bob);
                core.deposit(100 * ONE_USDT);
            }

            vm.prank(bob);
            core.challenge(alice, 5 * ONE_USDT);

            // INV-1: Σ vault == totalVaultLocked
            uint256 sumVaults = uint256(core.getBalance(alice)) + uint256(core.getBalance(bob));
            assertEq(uint256(core.totalVaultLocked()), sumVaults, "INV-1 broken on real USDT");

            // INV-2: heldUSDT ≥ totalVaultLocked
            assertGe(
                usdt.balanceOf(address(core)),
                uint256(core.totalVaultLocked()),
                "INV-2 broken on real USDT"
            );
        }
    }

    /// FORK-04: 全流程清算 —— 双方各自 withdraw 后合约持仓 = 0（无残留）
    function test_FORK_04_FullCycleNoResidual() public onlyOnFork {
        vm.prank(alice);
        core.summon(0, "a", "");
        vm.prank(bob);
        core.summon(1, "b", "");

        vm.prank(alice);
        core.deposit(200 * ONE_USDT);
        vm.prank(bob);
        core.deposit(200 * ONE_USDT);

        vm.prank(bob);
        core.challenge(alice, 30 * ONE_USDT);

        uint128 aBal = core.getBalance(alice);
        uint128 bBal = core.getBalance(bob);

        if (aBal > 0) {
            vm.prank(alice);
            core.withdraw(aBal);
        }
        if (bBal > 0) {
            vm.prank(bob);
            core.withdraw(bBal);
        }

        assertEq(core.totalVaultLocked(), 0, "totalVaultLocked not zeroed");
        assertEq(usdt.balanceOf(address(core)), 0, "core has residual USDT");
        assertEq(core.getBalance(alice), 0);
        assertEq(core.getBalance(bob), 0);
    }

    /// FORK-05: getPoolStatus 在真实 token 上语义正确
    function test_FORK_05_PoolStatusOnRealUSDT() public onlyOnFork {
        vm.prank(alice);
        core.summon(0, "a", "");
        vm.prank(alice);
        core.deposit(100 * ONE_USDT);

        (uint256 held, uint128 locked, uint256 surplus) = core.getPoolStatus();
        assertEq(held, 100 * ONE_USDT);
        assertEq(locked, 100 * ONE_USDT);
        assertEq(surplus, 0);
    }
}
