// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {CipherPetCore} from "../../src/CipherPetCore.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

/// @title T-CHL-* + T-CAP-* + T-UNCHK-* · 对称 vault challenge / payout 上限 / unchecked 块
contract ChallengeTest is CipherTestBase {
    uint128 internal constant CAP = type(uint128).max / 2;

    function setUp() public {
        _deploy();
    }

    function _setupBoth(uint128 aliceVault, uint128 bobVault) internal {
        _summonAndFund(ALICE, 0, 10_000e6, aliceVault);
        _summonAndFund(BOB, 1, 10_000e6, bobVault);
    }

    // =====================================================
    //                      T-CHL-*
    // =====================================================

    /// T-CHL-01: challenger vault 不足 revert
    function test_CHL_01_ChallengerVaultInsufficient() public {
        _setupBoth(TEN_USDT, 0); // BOB no vault
        vm.expectRevert(
            abi.encodeWithSelector(
                ICipherPetCore.InsufficientVaultBalance.selector,
                0,
                ONE_USDT
            )
        );
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);
    }

    /// T-CHL-02: defender vault 不足 revert（且 challenger 已经够）
    function test_CHL_02_DefenderVaultInsufficient() public {
        _setupBoth(0, TEN_USDT); // ALICE no vault, BOB has
        vm.expectRevert(
            abi.encodeWithSelector(
                ICipherPetCore.InsufficientVaultBalance.selector,
                0,
                ONE_USDT
            )
        );
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);
    }

    /// T-CHL-03: 双方 vault 恰好 == amount，all-in 成功
    function test_CHL_03_BothExactlyEqualAmount() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint128 lockedBefore = core.totalVaultLocked();

        vm.prank(BOB);
        address winner = core.challenge(ALICE, TEN_USDT);

        address loser = (winner == ALICE) ? BOB : ALICE;
        assertEq(core.getBalance(winner), 2 * TEN_USDT);
        assertEq(core.getBalance(loser), 0);
        assertEq(core.totalVaultLocked(), lockedBefore); // 净零
    }

    /// T-CHL-04: 合约 USDT 余额前后不变
    function test_CHL_04_NoUSDTBalanceMove() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint256 heldBefore = usdt.balanceOf(address(core));

        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        assertEq(usdt.balanceOf(address(core)), heldBefore);
    }

    /// T-CHL-05: 双方钱包 USDT 前后不变
    function test_CHL_05_NoWalletTouch() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint256 aWallet = usdt.balanceOf(ALICE);
        uint256 bWallet = usdt.balanceOf(BOB);

        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        assertEq(usdt.balanceOf(ALICE), aWallet);
        assertEq(usdt.balanceOf(BOB), bWallet);
    }

    /// T-CHL-06: 两侧 vault 之和守恒
    function test_CHL_06_VaultSumPreserved() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint256 sumBefore = uint256(core.getBalance(ALICE)) + uint256(core.getBalance(BOB));

        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        uint256 sumAfter = uint256(core.getBalance(ALICE)) + uint256(core.getBalance(BOB));
        assertEq(sumAfter, sumBefore);
    }

    /// T-CHL-07: totalVaultLocked 不变
    function test_CHL_07_TotalLockedUnchanged() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint128 lockedBefore = core.totalVaultLocked();

        vm.prank(BOB);
        core.challenge(ALICE, 3 * ONE_USDT);

        assertEq(core.totalVaultLocked(), lockedBefore);
    }

    /// T-CHL-08: 强制 defender 赢
    function test_CHL_08_DefenderWins() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint128 aBefore = core.getBalance(ALICE);
        uint128 bBefore = core.getBalance(BOB);

        _grindWinner(BOB, ALICE, ONE_USDT, /* wantChallengerWin */ false);
        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);

        assertEq(winner, ALICE);
        assertEq(core.getBalance(ALICE), aBefore - ONE_USDT + 2 * ONE_USDT);
        assertEq(core.getBalance(BOB), bBefore - ONE_USDT);
        assertEq(core.getVault(ALICE).wins, 1);
        assertEq(core.getVault(BOB).losses, 1);
    }

    /// T-CHL-09: 强制 challenger 赢
    function test_CHL_09_ChallengerWins() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        uint128 aBefore = core.getBalance(ALICE);
        uint128 bBefore = core.getBalance(BOB);

        _grindWinner(BOB, ALICE, ONE_USDT, true);
        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);

        assertEq(winner, BOB);
        assertEq(core.getBalance(ALICE), aBefore - ONE_USDT);
        assertEq(core.getBalance(BOB), bBefore - ONE_USDT + 2 * ONE_USDT);
        assertEq(core.getVault(BOB).wins, 1);
        assertEq(core.getVault(ALICE).losses, 1);
    }

    /// T-CHL-10: 战绩 + counters
    function test_CHL_10_RecordsAndCounters() public {
        _setupBoth(TEN_USDT, TEN_USDT);

        vm.prank(BOB);
        core.challenge(ALICE, 2 * ONE_USDT);

        ICipherPetCore.BattleLog memory b = core.getBattle(1);
        assertEq(b.id, 1);
        assertEq(b.challenger, BOB);
        assertEq(b.defender, ALICE);
        assertEq(b.amount, 2 * ONE_USDT);
        assertTrue(b.winner == ALICE || b.winner == BOB);
        assertEq(core.nextBattleId(), 1);
        assertEq(core.totalBattles(), 1);
        assertEq(core.totalVolume(), 2 * (2 * ONE_USDT));
    }

    /// T-CHL-11: 自挑战 revert（双方 vault 充足）
    function test_CHL_11_SelfChallengeReverts() public {
        _setupBoth(TEN_USDT, TEN_USDT);
        vm.expectRevert(ICipherPetCore.CannotChallengeSelf.selector);
        vm.prank(ALICE);
        core.challenge(ALICE, ONE_USDT);
    }

    /// 额外: challenger 未召唤
    function test_CHL_extra_ChallengerNotSummoned() public {
        _summonAndFund(ALICE, 0, 10_000e6, TEN_USDT);
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, BOB));
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);
    }

    /// 额外: defender 未召唤
    function test_CHL_extra_DefenderNotSummoned() public {
        _summonAndFund(ALICE, 0, 10_000e6, TEN_USDT);
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, BOB));
        vm.prank(ALICE);
        core.challenge(BOB, ONE_USDT);
    }

    // =====================================================
    //                      T-CAP-*
    // =====================================================

    /// T-CAP-01: amount == cap 成功
    function test_CAP_01_AtCapExactly() public {
        // 两位用户各持 CAP 数量的 vault；MockUSDT 可任意 mint
        _summonAndFund(ALICE, 0, CAP, CAP);
        _summonAndFund(BOB, 1, CAP, CAP);

        vm.prank(BOB);
        address winner = core.challenge(ALICE, CAP);

        // winner 收到精确 2*CAP，无溢出
        assertEq(core.getBalance(winner), uint128(2) * CAP);
    }

    /// T-CAP-02: amount == cap + 1 revert
    function test_CAP_02_OverCapByOne() public {
        uint128 over = CAP + 1;
        // 给双方足够余额以确保 cap 检查是先于 vault 检查触发的
        _summonAndFund(ALICE, 0, type(uint128).max, type(uint128).max);

        // 第二个用户 deposit type(uint128).max 会让 totalVaultLocked 溢出 → 改为只给少量
        _summonAndFund(BOB, 1, 100, 0);

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, over, CAP));
        vm.prank(BOB);
        core.challenge(ALICE, over);
    }

    /// T-CAP-03: amount == uint128.max revert
    function test_CAP_03_AtUintMax() public {
        _summonAndFund(ALICE, 0, type(uint128).max, type(uint128).max);
        _summonAndFund(BOB, 1, 100, 0);

        vm.expectRevert(
            abi.encodeWithSelector(
                ICipherPetCore.AmountBelowMin.selector,
                type(uint128).max,
                CAP
            )
        );
        vm.prank(BOB);
        core.challenge(ALICE, type(uint128).max);
    }

    /// T-CAP-04: payout = 2 * CAP 不溢出，winner vault 收到精确值
    function test_CAP_04_PayoutNoOverflowAtCap() public {
        _summonAndFund(ALICE, 0, CAP, CAP);
        _summonAndFund(BOB, 1, CAP, CAP);

        uint256 lockedBefore = uint256(core.totalVaultLocked());

        vm.prank(BOB);
        address winner = core.challenge(ALICE, CAP);

        address loser = (winner == ALICE) ? BOB : ALICE;
        // winner: CAP - CAP + 2*CAP = 2*CAP
        // loser : CAP - CAP = 0
        assertEq(uint256(core.getBalance(winner)), uint256(2) * uint256(CAP));
        assertEq(core.getBalance(loser), 0);
        // sum 守恒
        assertEq(
            uint256(core.getBalance(winner)) + uint256(core.getBalance(loser)),
            lockedBefore
        );
        assertEq(uint256(core.totalVaultLocked()), lockedBefore);
    }

    // =====================================================
    //                     T-UNCHK-*
    // =====================================================

    /// T-UNCHK-01: 双方余额恰好 == amount，unchecked 扣减到 0 无 panic
    function test_UNCHK_01_BothBalancesEqualAmount() public {
        _setupBoth(ONE_USDT, ONE_USDT);
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);
        // 测过则说明 unchecked 块在 balance == amount 的边界正常工作
        assertEq(core.totalVaultLocked(), 2 * ONE_USDT); // 余额仍在 winner 处
    }

    /// T-UNCHK-02: 余额 = amount + 1，剩余 1
    function test_UNCHK_02_OneLeftoverPerSide() public {
        uint128 amt = 5 * ONE_USDT;
        _setupBoth(amt + 1, amt + 1);
        vm.prank(BOB);
        address winner = core.challenge(ALICE, amt);
        address loser = (winner == ALICE) ? BOB : ALICE;
        assertEq(core.getBalance(loser), 1);
        assertEq(core.getBalance(winner), uint128(1) + 2 * amt);
    }

    /// T-UNCHK-03: onERC721Received 中尝试调 challenge —— 因攻击者 vault=0 自动失败
    function test_UNCHK_03_OnReceivedRecurseFailsAtVaultCheck() public {
        // 部署一个受害者（被挑战的对象），并存入足量 vault
        _summonAndFund(ALICE, 0, K_USDT, K_USDT);

        // 部署 malicious receiver
        MaliciousReceiver mal = new MaliciousReceiver(address(core), ALICE, ONE_USDT);

        // mal 调 summon → _safeMint 触发 onERC721Received → 在回调里调 challenge
        // mal vault=0 → challenge revert 内层，被外层 try/catch 吞掉，summon 自身仍成功
        mal.doSummon();

        // mal 应被成功召唤（summon 不会因内层 catch revert）
        assertTrue(core.hasSummoned(address(mal)));
        // 但攻击者 vault 仍为 0，挑战未发生：ALICE.balance 未动
        assertEq(core.getBalance(ALICE), K_USDT);
        assertEq(core.nextBattleId(), 0);
    }
}

/// @dev 用于 T-UNCHK-03：在 ERC721 mint 回调中尝试发动 challenge
contract MaliciousReceiver is IERC721Receiver {
    CipherPetCore public core;
    address public victim;
    uint128 public amount;
    bool public attackFired;

    constructor(address _core, address _victim, uint128 _amount) {
        core = CipherPetCore(_core);
        victim = _victim;
        amount = _amount;
    }

    function doSummon() external {
        core.summon(3, "mal", "ha");
    }

    function onERC721Received(
        address,
        address,
        uint256,
        bytes calldata
    ) external override returns (bytes4) {
        // 尝试在回调中挑战受害者
        try core.challenge(victim, amount) returns (address) {
            attackFired = true;
        } catch {
            attackFired = false;
        }
        return IERC721Receiver.onERC721Received.selector;
    }
}
