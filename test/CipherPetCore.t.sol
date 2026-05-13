// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {CipherPetCore} from "../src/CipherPetCore.sol";
import {ICipherPetCore} from "../src/ICipherPetCore.sol";
import {MockUSDT} from "./MockUSDT.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

contract CipherPetCoreTest is Test {
    CipherPetCore internal core;
    MockUSDT internal usdt;

    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant CAROL = address(0xCA101);

    uint128 internal constant ONE_USDT = 1e6;
    uint128 internal constant TEN_USDT = 10e6;
    uint128 internal constant HUNDRED_USDT = 100e6;
    uint128 internal constant K_USDT = 1000e6;

    event PetSummoned(
        address indexed user,
        uint8 typeIdx,
        uint32 summonedAt,
        uint256 tokenId,
        string nickname
    );
    event VaultBalanceChanged(address indexed user, uint128 newBalance, int128 delta);
    event BattleResolved(
        uint256 indexed battleId,
        address indexed challenger,
        address indexed defender,
        uint128 amount,
        address winner
    );

    // ============================================================
    //                          SETUP
    // ============================================================

    function setUp() public {
        usdt = new MockUSDT();
        core = new CipherPetCore(address(usdt));

        // 给三个测试地址各发 10,000 USDT
        usdt.mint(ALICE, 10_000e6);
        usdt.mint(BOB, 10_000e6);
        usdt.mint(CAROL, 10_000e6);

        // 全部预授权
        vm.prank(ALICE);
        usdt.approve(address(core), type(uint256).max);
        vm.prank(BOB);
        usdt.approve(address(core), type(uint256).max);
        vm.prank(CAROL);
        usdt.approve(address(core), type(uint256).max);
    }

    function _summonAll() internal {
        vm.prank(ALICE);
        core.summon(0, "alice", "DeFi Strategist");
        vm.prank(BOB);
        core.summon(1, "bob", "Trench Sniper");
        vm.prank(CAROL);
        core.summon(2, "carol", "Diamond Sage");
    }

    // ============================================================
    //                         SUMMON TESTS
    // ============================================================

    function test_Summon_Success() public {
        vm.expectEmit(true, false, false, true);
        emit PetSummoned(ALICE, 0, uint32(block.timestamp), 1, "alice");

        vm.prank(ALICE);
        core.summon(0, "alice", "hello world");

        ICipherPetCore.Pet memory p = core.getPet(ALICE);
        assertEq(p.typeIdx, 0);
        assertEq(p.nickname, "alice");
        assertEq(p.quote, "hello world");
        assertEq(p.summonedAt, uint32(block.timestamp));

        assertTrue(core.hasSummoned(ALICE));
        assertEq(core.petTokenId(ALICE), 1);
        assertEq(core.ownerOf(1), ALICE);
        assertEq(core.totalSummoned(), 1);
    }

    function test_Summon_EmptyNicknameAllowed() public {
        // 前端默认会传 addr[0:6]，但空昵称合约层允许
        vm.prank(ALICE);
        core.summon(0, "", "x");
        ICipherPetCore.Pet memory p = core.getPet(ALICE);
        assertEq(p.nickname, "");
    }

    function test_Summon_RevertOnNicknameTooLong() public {
        string memory longNick = "012345678901234567890123456789012"; // 33 bytes
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.InvalidNicknameLength.selector, 33));
        vm.prank(ALICE);
        core.summon(0, longNick, "");
    }

    function test_Summon_RevertOnDouble() public {
        vm.prank(ALICE);
        core.summon(0, "alice", "first");

        vm.expectRevert(ICipherPetCore.AlreadySummoned.selector);
        vm.prank(ALICE);
        core.summon(1, "alice", "second");
    }

    function test_Summon_RevertOnInvalidType() public {
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.InvalidPersonaType.selector, uint8(8)));
        vm.prank(ALICE);
        core.summon(8, "alice", "x");
    }

    function test_Summon_RevertOnQuoteTooLong() public {
        string memory longQuote = "0123456789012345678901234567890123456789012345678901234567890123456"; // 67 chars
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.InvalidQuoteLength.selector, 67));
        vm.prank(ALICE);
        core.summon(0, "alice", longQuote);
    }

    function test_Summon_PetTypeCount() public {
        vm.prank(ALICE);
        core.summon(0, "alice", "");
        vm.prank(BOB);
        core.summon(0, "bob", "");
        vm.prank(CAROL);
        core.summon(1, "carol", "");

        assertEq(core.getRarity(0), 6_666); // 2/3 = 66.66%
        assertEq(core.getRarity(1), 3_333); // 1/3 = 33.33%
    }

    // ============================================================
    //                       SOULBOUND TESTS
    // ============================================================

    function test_Soulbound_TransferReverts() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(ICipherPetCore.SoulboundNotTransferable.selector);
        vm.prank(ALICE);
        core.transferFrom(ALICE, BOB, 1);
    }

    function test_Soulbound_SafeTransferReverts() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(ICipherPetCore.SoulboundNotTransferable.selector);
        vm.prank(ALICE);
        core.safeTransferFrom(ALICE, BOB, 1);
    }

    function test_Soulbound_ApproveReverts() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(ICipherPetCore.SoulboundNotTransferable.selector);
        vm.prank(ALICE);
        core.approve(BOB, 1);
    }

    function test_Soulbound_SetApprovalForAllReverts() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(ICipherPetCore.SoulboundNotTransferable.selector);
        vm.prank(ALICE);
        core.setApprovalForAll(BOB, true);
    }

    // ============================================================
    //                        VAULT TESTS
    // ============================================================

    function test_Deposit_Success() public {
        _summonAll();

        vm.expectEmit(true, false, false, true);
        emit VaultBalanceChanged(ALICE, TEN_USDT, int128(TEN_USDT));

        vm.prank(ALICE);
        core.deposit(TEN_USDT);

        assertEq(core.getBalance(ALICE), TEN_USDT);
        assertEq(usdt.balanceOf(address(core)), TEN_USDT);
    }

    function test_Deposit_RevertIfNotSummoned() public {
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, ALICE));
        vm.prank(ALICE);
        core.deposit(TEN_USDT);
    }

    function test_Deposit_LargeAmount_NoCap() public {
        // v2 移除了 VAULT_CAP，验证大额存入无上限
        _summonAll();
        vm.prank(ALICE);
        core.deposit(K_USDT); // 1000 USDT
        vm.prank(ALICE);
        core.deposit(K_USDT); // 再加 1000 USDT
        assertEq(core.getBalance(ALICE), 2 * K_USDT);
    }

    function test_Deposit_RevertOnZero() public {
        _summonAll();
        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, 0, 1));
        vm.prank(ALICE);
        core.deposit(0);
    }

    function test_Withdraw_Success() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(TEN_USDT);

        uint256 balBefore = usdt.balanceOf(ALICE);

        vm.prank(ALICE);
        core.withdraw(TEN_USDT);

        assertEq(core.getBalance(ALICE), 0);
        assertEq(usdt.balanceOf(ALICE), balBefore + TEN_USDT);
    }

    function test_Withdraw_RevertIfInsufficient() public {
        _summonAll();
        vm.expectRevert(
            abi.encodeWithSelector(ICipherPetCore.InsufficientVaultBalance.selector, 0, TEN_USDT)
        );
        vm.prank(ALICE);
        core.withdraw(TEN_USDT);
    }

    // ============================================================
    //                       CHALLENGE TESTS
    // ============================================================

    function test_Challenge_RevertIfChallengerNotSummoned() public {
        vm.prank(BOB);
        core.summon(1, "", "");
        vm.prank(BOB);
        core.deposit(TEN_USDT);

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, ALICE));
        vm.prank(ALICE);
        core.challenge(BOB, ONE_USDT);
    }

    function test_Challenge_RevertIfDefenderNotSummoned() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.NotSummoned.selector, BOB));
        vm.prank(ALICE);
        core.challenge(BOB, ONE_USDT);
    }

    function test_Challenge_RevertOnSelfChallenge() public {
        vm.prank(ALICE);
        core.summon(0, "", "");

        vm.expectRevert(ICipherPetCore.CannotChallengeSelf.selector);
        vm.prank(ALICE);
        core.challenge(ALICE, ONE_USDT);
    }

    function test_Challenge_RevertOnAmountBelowMin() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(TEN_USDT);

        // v2: MIN_STAKE_PER_BATTLE = 0.01 USDT (1e4)，低于 1e4 必须 revert
        uint128 MIN = core.MIN_STAKE_PER_BATTLE();
        vm.expectRevert(
            abi.encodeWithSelector(ICipherPetCore.AmountBelowMin.selector, MIN - 1, MIN)
        );
        vm.prank(BOB);
        core.challenge(ALICE, MIN - 1);
    }

    function test_Challenge_AcceptsLargeAmount_NoCap() public {
        // v2 移除 MAX_STAKE，验证超大押注仍能进入合约（卡点变成防御者 vault 余额）
        _summonAll();
        // ALICE 存入 2000 USDT 作防御金
        vm.prank(ALICE);
        core.deposit(2 * K_USDT);

        // BOB 钱包要够 1500 USDT （比旧 MAX 10 USDT 高 150 倍）
        uint128 huge = 1500 * ONE_USDT;
        usdt.mint(BOB, huge);
        vm.prank(BOB);
        usdt.approve(address(core), huge);

        vm.prank(BOB);
        core.challenge(ALICE, huge);
        // 应当能正常执行而不 revert，不必断言胜负
    }

    function test_Challenge_RevertIfDefenderVaultInsufficient() public {
        _summonAll();
        // ALICE 没存钱

        vm.expectRevert(abi.encodeWithSelector(ICipherPetCore.InsufficientVaultBalance.selector, 0, ONE_USDT));
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);
    }

    function test_Challenge_DefenderWins_Scenario() public {
        _summonAll();

        vm.prank(ALICE);
        core.deposit(TEN_USDT); // A vault = 10

        uint256 bobBalBefore = usdt.balanceOf(BOB);

        // 构造一个让 defender 赢的 seed：通过 vm.roll/warp 调整 blockhash/timestamp/prevrandao
        // 由于 seed & 1 的不确定性，我们用循环搜索一个 defender-win 的场景
        bool foundDefenderWin;
        for (uint256 i; i < 50; i++) {
            vm.warp(block.timestamp + 1);
            vm.roll(block.number + 1);
            // simulate the call
            bytes32 seed = keccak256(
                abi.encodePacked(
                    BOB,
                    ALICE,
                    ONE_USDT,
                    blockhash(block.number - 1),
                    block.timestamp,
                    block.prevrandao,
                    core.nextBattleId() + 1
                )
            );
            if ((uint256(seed) & 1) == 0) {
                foundDefenderWin = true;
                break;
            }
        }
        assertTrue(foundDefenderWin, "could not find a defender-win seed in 50 tries");

        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);
        assertEq(winner, ALICE);

        // A 赢：A.vault = (10 - 1) + 2 = 11
        assertEq(core.getBalance(ALICE), TEN_USDT - ONE_USDT + ONE_USDT * 2);
        // B 钱包扣了 1 USDT 没赢回
        assertEq(usdt.balanceOf(BOB), bobBalBefore - ONE_USDT);
        // 战绩
        ICipherPetCore.Vault memory aVault = core.getVault(ALICE);
        ICipherPetCore.Vault memory bVault = core.getVault(BOB);
        assertEq(aVault.wins, 1);
        assertEq(bVault.losses, 1);
    }

    function test_Challenge_ChallengerWins_Scenario() public {
        _summonAll();

        vm.prank(ALICE);
        core.deposit(TEN_USDT);

        uint256 bobBalBefore = usdt.balanceOf(BOB);

        // 搜索一个 challenger-win 的场景
        bool foundChallengerWin;
        for (uint256 i; i < 50; i++) {
            vm.warp(block.timestamp + 1);
            vm.roll(block.number + 1);
            bytes32 seed = keccak256(
                abi.encodePacked(
                    BOB,
                    ALICE,
                    ONE_USDT,
                    blockhash(block.number - 1),
                    block.timestamp,
                    block.prevrandao,
                    core.nextBattleId() + 1
                )
            );
            if ((uint256(seed) & 1) == 1) {
                foundChallengerWin = true;
                break;
            }
        }
        assertTrue(foundChallengerWin, "could not find a challenger-win seed in 50 tries");

        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);
        assertEq(winner, BOB);

        // A 输：A.vault = 10 - 1 = 9
        assertEq(core.getBalance(ALICE), TEN_USDT - ONE_USDT);
        // B 净赚 1：钱包 = 原 - 1（押注） + 2（奖金）= 原 + 1
        assertEq(usdt.balanceOf(BOB), bobBalBefore + ONE_USDT);
        // 战绩
        ICipherPetCore.Vault memory aVault = core.getVault(ALICE);
        ICipherPetCore.Vault memory bVault = core.getVault(BOB);
        assertEq(aVault.losses, 1);
        assertEq(bVault.wins, 1);
    }

    // ============================================================
    //                    RANDOMNESS / FAIRNESS
    // ============================================================

    function testFuzz_Challenge_BattleLogged(uint8 randAmount) public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(K_USDT);

        // amount in [1, 10] USDT
        uint128 amount = uint128(ONE_USDT) + (uint128(randAmount) % uint128(TEN_USDT - ONE_USDT + 1));

        vm.prank(BOB);
        core.challenge(ALICE, amount);

        ICipherPetCore.BattleLog memory b = core.getBattle(1);
        assertEq(b.id, 1);
        assertEq(b.challenger, BOB);
        assertEq(b.defender, ALICE);
        assertEq(b.amount, amount);
        assertTrue(b.winner == ALICE || b.winner == BOB);
    }

    function test_FairnessOverTrials() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(K_USDT);

        // 让 ALICE 也能挑战 BOB（互相，且双方 vault 充足）
        vm.prank(BOB);
        core.deposit(K_USDT);

        uint256 challengerWins;
        uint256 defenderWins;
        uint256 trials = 200;

        for (uint256 i = 0; i < trials; i++) {
            // 每次换不同 block 让 prevrandao 变化
            vm.roll(block.number + 1);
            vm.warp(block.timestamp + 12);

            // 由 CAROL 触发 — 但 CAROL 没存钱，所以让 CAROL 挑战 ALICE 不行
            // 这里改用 BOB 挑战 ALICE
            // BOB vault 余额不变（挑战者从钱包扣）
            // ALICE vault 可能因输赢变化，注意 reset
            uint128 startBal = core.getBalance(ALICE);
            if (startBal < ONE_USDT) {
                // ALICE 没钱了 → withdraw + redeposit reset
                if (startBal > 0) {
                    vm.prank(ALICE);
                    core.withdraw(startBal);
                }
                vm.prank(ALICE);
                core.deposit(TEN_USDT);
            }

            vm.prank(BOB);
            address winner = core.challenge(ALICE, ONE_USDT);
            if (winner == BOB) challengerWins++;
            else defenderWins++;
        }

        // 50/50 fair：允许 ±15% 偏差（trials=200 时 95% CI 约 ±7%，给宽容空间）
        uint256 lower = (trials * 35) / 100;
        uint256 upper = (trials * 65) / 100;
        assertTrue(
            challengerWins >= lower && challengerWins <= upper,
            "fairness check: distribution out of 35%~65% range"
        );
    }

    // ============================================================
    //                       VIEW HELPERS
    // ============================================================

    function test_WinRate_NoBattles() public {
        _summonAll();
        assertEq(core.getWinRate(ALICE), 50);
    }

    function test_GetUserBattles_Pagination() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(K_USDT);

        // 5 场战斗
        for (uint256 i = 0; i < 5; i++) {
            vm.roll(block.number + 1);
            vm.warp(block.timestamp + 60);
            vm.prank(BOB);
            core.challenge(ALICE, ONE_USDT);
            // 补满 ALICE vault
            uint128 bal = core.getBalance(ALICE);
            if (bal < K_USDT / 2) {
                vm.prank(ALICE);
                if (bal > 0) core.withdraw(bal);
                vm.prank(ALICE);
                core.deposit(K_USDT);
            }
        }

        ICipherPetCore.BattleLog[] memory page1 = core.getUserBattles(BOB, 0, 3);
        assertEq(page1.length, 3);
        // 最新在前
        assertEq(page1[0].id, 5);
        assertEq(page1[1].id, 4);
        assertEq(page1[2].id, 3);

        ICipherPetCore.BattleLog[] memory page2 = core.getUserBattles(BOB, 3, 10);
        assertEq(page2.length, 2);
        assertEq(page2[0].id, 2);
        assertEq(page2[1].id, 1);
    }

    function test_GetChallengeableTargets() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(TEN_USDT);
        vm.prank(CAROL);
        core.deposit(2 * ONE_USDT);

        // BOB 想押 5 USDT，能挑战谁？应该只有 ALICE
        vm.prank(BOB);
        address[] memory targets = core.getChallengeableTargets(5 * ONE_USDT, 0, 10);
        assertEq(targets.length, 1);
        assertEq(targets[0], ALICE);

        // BOB 想押 1 USDT，ALICE + CAROL 都可
        vm.prank(BOB);
        address[] memory targets2 = core.getChallengeableTargets(ONE_USDT, 0, 10);
        assertEq(targets2.length, 2);
    }

    function test_ProtocolStats() public {
        _summonAll();
        vm.prank(ALICE);
        core.deposit(K_USDT);

        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        (uint256 ts, uint256 tb, uint256 tv) = core.getProtocolStats();
        assertEq(ts, 3);
        assertEq(tb, 1);
        assertEq(tv, ONE_USDT * 2); // 双方押注总额
    }

    // ============================================================
    //                       INVARIANT TESTS
    // ============================================================
    // 全局不变量：合约持有的 USDT >= 所有 vault 余额之和
    // 任何时刻，合约都"未亏待"任何用户
}
