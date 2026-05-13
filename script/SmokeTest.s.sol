// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {CipherPetCore} from "../src/CipherPetCore.sol";
import {ICipherPetCore} from "../src/ICipherPetCore.sol";
import {MockUSDT} from "../test/MockUSDT.sol";

/// @notice 部署后的"冒烟测试"：在 testnet 上跑一遍完整流程
///         用法：
///           forge script script/SmokeTest.s.sol:SmokeTest \
///             --rpc-url $XLAYER_TESTNET_RPC_URL \
///             --private-key $PRIVATE_KEY --broadcast
///
///         前置：.env 已填好 MOCK_USDT_ADDRESS + CIPHERPET_CORE_ADDRESS
contract SmokeTest is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address me = vm.addr(pk);
        address usdtAddr = vm.envAddress("MOCK_USDT_ADDRESS");
        address coreAddr = vm.envAddress("CIPHERPET_CORE_ADDRESS");

        MockUSDT usdt = MockUSDT(usdtAddr);
        CipherPetCore core = CipherPetCore(coreAddr);

        console.log("==================================================");
        console.log("  SMOKE TEST");
        console.log("==================================================");
        console.log("Me:   ", me);
        console.log("USDT: ", usdtAddr);
        console.log("Core: ", coreAddr);
        console.log("--------------------------------------------------");

        vm.startBroadcast(pk);

        // Step 1: Approve USDT (max)
        if (usdt.allowance(me, coreAddr) < 1000e6) {
            usdt.approve(coreAddr, type(uint256).max);
            console.log("[1] approve USDT done");
        } else {
            console.log("[1] approve USDT already set");
        }

        // Step 2: Summon if not summoned
        if (!core.hasSummoned(me)) {
            core.summon(0, "SmokeTester", "Smoke test pet");
            console.log("[2] summon done");
        } else {
            console.log("[2] already summoned, skip");
        }

        // Step 3: Mint 100 USDT to self if balance < 50
        if (usdt.balanceOf(me) < 50e6) {
            usdt.mint(me, 100e6);
            console.log("[3] minted 100 USDT to self");
        }

        // Step 4: Deposit 50 USDT (if balance < 50)
        if (core.getBalance(me) < 50e6) {
            core.deposit(50e6);
            console.log("[4] deposited 50 USDT");
        } else {
            console.log("[4] vault already >= 50 USDT, skip");
        }

        // Step 5: 准备一个 bot 地址（用 pk 派生 + 1）来做 challenger
        // 注意：这里不能从 broadcast 切换签名者，所以只演示读
        ICipherPetCore.Vault memory v = core.getVault(me);
        console.log("[5] My vault balance:", v.balance);
        console.log("    Wins / Losses:   ", v.wins, "/", v.losses);
        console.log("    Win rate:         %", core.getWinRate(me));

        vm.stopBroadcast();

        // Step 6: 全局统计
        (uint256 ts, uint256 tb, uint256 tv) = core.getProtocolStats();
        console.log("[6] Protocol stats:");
        console.log("    totalSummoned: ", ts);
        console.log("    totalBattles:  ", tb);
        console.log("    totalVolume:   ", tv);
        console.log("==================================================");
        console.log("Smoke test PASSED");
    }
}
