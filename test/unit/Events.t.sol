// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CipherTestBase} from "../helpers/CipherTestBase.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {Vm} from "forge-std/Vm.sol";

/// @title T-EVT-* · 事件审计可重放
/// @dev   challenge 必须发出**恰好 3 条** VaultBalanceChanged + 1 条 BattleResolved
contract EventsTest is CipherTestBase {
    event VaultBalanceChanged(address indexed user, uint128 newBalance, int128 delta);
    event BattleResolved(
        uint256 indexed battleId,
        address indexed challenger,
        address indexed defender,
        uint128 amount,
        address winner
    );

    // 必须本地重新声明（topic0 哈希需匹配）
    bytes32 internal constant VBC_TOPIC = keccak256("VaultBalanceChanged(address,uint128,int128)");
    bytes32 internal constant BR_TOPIC =
        keccak256("BattleResolved(uint256,address,address,uint128,address)");

    function setUp() public {
        _deploy();
        _summonAndFund(ALICE, 0, K_USDT, TEN_USDT);
        _summonAndFund(BOB, 1, K_USDT, TEN_USDT);
    }

    /// T-EVT-01: 1 笔 challenge 发出恰好 3 条 VaultBalanceChanged
    function test_EVT_01_ExactlyThreeVaultEvents() public {
        vm.recordLogs();
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 vbcCount;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == VBC_TOPIC) vbcCount++;
        }
        assertEq(vbcCount, 3, "should emit exactly 3 VaultBalanceChanged");
    }

    /// T-EVT-02: 顺序 challenger(-) → defender(-) → winner(+)
    function test_EVT_02_EventOrderingDeterministic() public {
        vm.recordLogs();
        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        address[] memory order = new address[](3);
        uint256 idx;
        for (uint256 i = 0; i < logs.length && idx < 3; i++) {
            if (logs[i].topics[0] == VBC_TOPIC) {
                order[idx++] = address(uint160(uint256(logs[i].topics[1])));
            }
        }
        assertEq(order[0], BOB, "first event must be challenger");
        assertEq(order[1], ALICE, "second event must be defender");
        assertEq(order[2], winner, "third event must be winner");
    }

    /// T-EVT-03: 三条 delta 之和为 0
    function test_EVT_03_DeltaSumZero() public {
        vm.recordLogs();
        vm.prank(BOB);
        core.challenge(ALICE, 2 * ONE_USDT);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        int256 sum;
        uint256 found;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == VBC_TOPIC) {
                (, int128 delta) = abi.decode(logs[i].data, (uint128, int128));
                sum += int256(delta);
                found++;
            }
        }
        assertEq(found, 3);
        assertEq(sum, 0, "challenge delta should be net zero");
    }

    /// T-EVT-04: 每条 newBalance 与 storage 实时余额一致（终态对齐）
    function test_EVT_04_NewBalanceMatchesStorage() public {
        vm.recordLogs();
        vm.prank(BOB);
        address winner = core.challenge(ALICE, ONE_USDT);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        // 第 3 条（winner 进账）的 newBalance 必须等于 storage 中 winner 当前余额
        uint256 idx;
        uint128 lastWinnerBalance;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == VBC_TOPIC) {
                address user = address(uint160(uint256(logs[i].topics[1])));
                (uint128 newBal, ) = abi.decode(logs[i].data, (uint128, int128));
                if (idx == 2) {
                    assertEq(user, winner);
                    lastWinnerBalance = newBal;
                }
                idx++;
            }
        }
        assertEq(lastWinnerBalance, core.getBalance(winner));
    }

    /// T-EVT-05: BattleResolved 在 3 条 VaultBalanceChanged 之后
    function test_EVT_05_BattleResolvedEmittedLast() public {
        vm.recordLogs();
        vm.prank(BOB);
        core.challenge(ALICE, ONE_USDT);

        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 vbcSeen;
        uint256 brAtIdx = type(uint256).max;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == VBC_TOPIC) vbcSeen++;
            else if (logs[i].topics[0] == BR_TOPIC) {
                brAtIdx = i;
                break;
            }
        }
        assertTrue(brAtIdx != type(uint256).max, "BattleResolved missing");
        assertEq(vbcSeen, 3, "must see 3 VBC before BattleResolved");
    }

    /// T-EVT-06: deposit / withdraw 各发一条 VaultBalanceChanged
    function test_EVT_06_DepositWithdrawEvents() public {
        vm.expectEmit(true, false, false, true, address(core));
        emit VaultBalanceChanged(ALICE, TEN_USDT + 5 * ONE_USDT, int128(int256(5 * uint256(ONE_USDT))));
        vm.prank(ALICE);
        core.deposit(5 * ONE_USDT);

        vm.expectEmit(true, false, false, true, address(core));
        emit VaultBalanceChanged(ALICE, TEN_USDT, -int128(int256(5 * uint256(ONE_USDT))));
        vm.prank(ALICE);
        core.withdraw(5 * ONE_USDT);
    }
}
