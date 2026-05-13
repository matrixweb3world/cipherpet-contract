// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {CipherPetCore} from "../src/CipherPetCore.sol";

/// @notice CipherPetCore v2 mainnet 部署
///         - 不部署 MockUSDT，复用 X Layer 生产 USDT (0x779d...3736)
///         - v2 改动：MIN_STAKE_PER_BATTLE = 0.01 USDT · 删除 MAX_STAKE / VAULT_CAP
///         用法：
///           source .env
///           forge script script/DeployMainnetV2.s.sol:DeployMainnetV2 \
///             --rpc-url $XLAYER_RPC_URL \
///             --private-key $PRIVATE_KEY \
///             --broadcast --slow
contract DeployMainnetV2 is Script {
    /// X Layer mainnet USDT (USD₮0)
    address constant USDT_MAINNET = 0x779Ded0c9e1022225f8E0630b35a9b54bE713736;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        require(block.chainid == 196, "must run on X Layer mainnet (chainId 196)");

        console.log("==================================================");
        console.log("  CipherPetCore v2 Mainnet Deploy");
        console.log("==================================================");
        console.log("Chain ID: ", block.chainid);
        console.log("Deployer: ", deployer);
        console.log("Balance:  ", deployer.balance, "wei OKB");
        console.log("USDT:     ", USDT_MAINNET);
        console.log("--------------------------------------------------");

        vm.startBroadcast(deployerKey);
        CipherPetCore core = new CipherPetCore(USDT_MAINNET);
        vm.stopBroadcast();

        console.log("");
        console.log(">>> CipherPetCore v2 deployed at:");
        console.log(">>> ", address(core));
        console.log("");
        console.log("v2 constants:");
        console.log("  MIN_STAKE_PER_BATTLE:", core.MIN_STAKE_PER_BATTLE(), "(0.01 USDT)");
        console.log("  MAX_PERSONA_TYPE:    ", core.MAX_PERSONA_TYPE());
        console.log("  MAX_NICKNAME_LENGTH: ", core.MAX_NICKNAME_LENGTH());
        console.log("  MAX_QUOTE_LENGTH:    ", core.MAX_QUOTE_LENGTH());
        console.log("");
        console.log("Update everywhere:");
        console.log("  CIPHERPET_CORE_MAINNET_V2=", address(core));
        console.log("==================================================");
    }
}
