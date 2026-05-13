// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {CipherPetCore} from "../src/CipherPetCore.sol";
import {MockUSDT} from "../test/MockUSDT.sol";

/// @notice 标准部署：MockUSDT + CipherPetCore
///         用法：
///           forge script script/Deploy.s.sol:Deploy \
///             --rpc-url $XLAYER_TESTNET_RPC_URL \
///             --private-key $PRIVATE_KEY \
///             --broadcast --verify
///
///         部署后，地址会打印在 console，记得回填到 .env：
///           MOCK_USDT_ADDRESS=0x...
///           CIPHERPET_CORE_ADDRESS=0x...
contract Deploy is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        console.log("==================================================");
        console.log("  CipherPet Deploy");
        console.log("==================================================");
        console.log("Chain ID: ", block.chainid);
        console.log("Deployer: ", deployer);
        console.log("Balance:  ", deployer.balance, "wei (OKB)");
        console.log("--------------------------------------------------");

        vm.startBroadcast(deployerKey);

        // 1. Deploy MockUSDT
        MockUSDT usdt = new MockUSDT();
        console.log("MockUSDT deployed at:    ", address(usdt));

        // 2. Deploy CipherPetCore
        CipherPetCore core = new CipherPetCore(address(usdt));
        console.log("CipherPetCore deployed at:", address(core));

        // 3. Mint 10,000 USDT 给 deployer 自己（demo 准备金）
        usdt.mint(deployer, 10_000e6);
        console.log("Minted 10,000 USDT to deployer for demo");

        vm.stopBroadcast();

        console.log("--------------------------------------------------");
        console.log("Update .env with:");
        console.log("  MOCK_USDT_ADDRESS=", address(usdt));
        console.log("  CIPHERPET_CORE_ADDRESS=", address(core));
        console.log("==================================================");
    }
}
