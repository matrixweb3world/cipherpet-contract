// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {CipherPetCore} from "../../src/CipherPetCore.sol";
import {ICipherPetCore} from "../../src/ICipherPetCore.sol";
import {MockUSDT} from "../MockUSDT.sol";

/// @title 共享测试基座：部署 + 召唤 + 资金 + winner-grind 工具
/// @dev   _grindWinner 必须紧接在被测 challenge() 之前调用
abstract contract CipherTestBase is Test {
    CipherPetCore internal core;
    MockUSDT internal usdt;

    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    address internal constant CAROL = address(0xCA101);
    address internal constant DAVE = address(0xDA7E);

    uint128 internal constant ONE_USDT = 1e6;
    uint128 internal constant TEN_USDT = 10e6;
    uint128 internal constant HUNDRED_USDT = 100e6;
    uint128 internal constant K_USDT = 1000e6;

    function _deploy() internal {
        usdt = new MockUSDT();
        core = new CipherPetCore(address(usdt));
    }

    function _giveAndApprove(address who, uint256 walletAmount) internal {
        usdt.mint(who, walletAmount);
        vm.prank(who);
        usdt.approve(address(core), type(uint256).max);
    }

    function _summon(address who, uint8 typeIdx) internal {
        vm.prank(who);
        core.summon(typeIdx, "", "");
    }

    /// @dev 一站式：mint → approve → summon → 可选 deposit
    function _summonAndFund(
        address who,
        uint8 typeIdx,
        uint256 walletAmount,
        uint128 vaultAmount
    ) internal {
        _giveAndApprove(who, walletAmount);
        _summon(who, typeIdx);
        if (vaultAmount > 0) {
            vm.prank(who);
            core.deposit(vaultAmount);
        }
    }

    /// @dev grind block/time 直至下一笔 challenge() 的 seed 产生指定 winner
    ///      pure-view，不消耗 gas；超 256 次仍未找到则抛
    function _grindWinner(
        address ch,
        address d,
        uint128 amount,
        bool wantChallengerWin
    ) internal {
        for (uint256 i = 0; i < 256; i++) {
            uint256 nextId = core.nextBattleId() + 1;
            bytes32 seed = keccak256(
                abi.encodePacked(
                    ch,
                    d,
                    amount,
                    blockhash(block.number - 1),
                    block.timestamp,
                    block.prevrandao,
                    nextId
                )
            );
            bool chWins = (uint256(seed) & 1) == 1;
            if (chWins == wantChallengerWin) return;
            vm.roll(block.number + 1);
            vm.warp(block.timestamp + 1);
        }
        revert("CipherTestBase: grind exhausted");
    }
}
