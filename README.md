# 0xSoul · CipherPetCore

> 链魂 0xSoul · XLayer 上的链上灵魂协议
> Soulbound ERC-721 + Vault + 即时 1v1 PvP（链上 50/50 随机）

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Foundry](https://img.shields.io/badge/Foundry-v0.2-orange)](https://book.getfoundry.sh/)
[![Solidity 0.8.24](https://img.shields.io/badge/Solidity-0.8.24-blue)](https://docs.soliditylang.org/)

---

## 部署地址（XLayer mainnet · chainId 196）

| 合约 | 地址 |
|------|------|
| **CipherPetCore v2** | [`0x1e58374A103BB37613586B79f7c9aA90fb1b6d26`](https://www.oklink.com/xlayer/address/0x1e58374A103BB37613586B79f7c9aA90fb1b6d26) |
| USDT (stake token) | [`0x779Ded0c9e1022225f8E0630b35a9b54bE713736`](https://www.oklink.com/xlayer/address/0x779Ded0c9e1022225f8E0630b35a9b54bE713736) |

部署时间: 2026-05-13

---

## 设计原则

```
✦ 0 协议费 / 0 admin function / 部署后参数 immutable
✦ Soulbound ERC-721（Pet 永远绑定 owner，不可转）
✦ 一笔 tx 完成 challenge + 押注 + 上链随机 + 结算
✦ 全部依赖 OpenZeppelin v5 审计过的基类
✦ 反重入保护 + SafeERC20 + CEI 模式
```

---

## v2 改动（vs v1）

| 维度 | v1 | v2 |
|---|---|---|
| `MIN_STAKE_PER_BATTLE` | 1 USDT (1e6) | **0.01 USDT (1e4)** —— 极低门槛 |
| `MAX_STAKE_PER_BATTLE` | 10 USDT | **删除**（无上限，靠经济原理约束） |
| `VAULT_CAP` | 1000 USDT | **删除**（无上限） |
| 错误码 | `AmountOutOfRange(amount, min, max)` | `AmountBelowMin(amount, min)` |
| 错误码 | `VaultCapExceeded(would, cap)` | 删除 |

**为什么 v2**：v1 的 `MAX_STAKE` / `VAULT_CAP` 是 hackathon 原型期的人为常量；v2 后靠链上经济原理（被挑战者 vault 余额 + ERC-20 总量 + uint128 上限）自然约束，更接近真实 DeFi 设计。

---

## 安全审计（专业角度）

| 风险维度 | 缓解 |
|---|---|
| **重入攻击** | `ReentrancyGuard` + CEI 模式（Checks-Effects-Interactions） |
| **整数溢出** | Solidity 0.8+ checked arithmetic + `uint128` 上限 3.4e38 >> USDT 总流通量 |
| **Soulbound 强制** | `transfer / safeTransferFrom / approve / setApprovalForAll` 全 override → revert |
| **SafeERC20** | OpenZeppelin SafeERC20 防 USDT 非标准 return false |
| **链上随机** | `keccak256(blockhash + prevrandao + tx.origin + ...)` · 50/50 PvP 操纵收益有限 |
| **DoS via gas** | view 函数全 pagination（`getUserBattles(offset, limit)` 等） |
| **资金守恒** | `invariant_VaultSolvency` —— 合约持有 USDT == 所有 vault 余额之和 |
| **总数稳定** | `invariant_TotalSummonedStable` —— 总召唤数 == `_allSummoned.length` |

### 测试覆盖

```
forge test
═════════════════════════════════════════════════════════════════
Ran 31 unit tests · 31 passed · 0 failed
Ran 2 invariant tests · 256 runs × 50 calls = 12800 调用 · 0 reverts
```

12800 次随机调用 0 失败，证明 v2 阈值改动后 **资金守恒 + 总数稳定** 两条核心不变量仍然 hold。

---

## 快速开始

### 安装

```bash
git clone https://github.com/<your-org>/cipherpet-contract.git
cd cipherpet-contract
forge install
```

### 测试

```bash
forge test -vv
```

### 部署（XLayer mainnet）

```bash
cp .env.example .env
# 填入 PRIVATE_KEY + XLAYER_RPC_URL

source .env
forge script script/DeployMainnetV2.s.sol:DeployMainnetV2 \
  --rpc-url $XLAYER_RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast --slow
```

---

## 链上验证（OKLink Source Code Verification）

**导出 standard JSON input**：

```bash
mkdir -p verification
forge verify-contract 0x1e58374A103BB37613586B79f7c9aA90fb1b6d26 \
  src/CipherPetCore.sol:CipherPetCore \
  --chain 196 \
  --show-standard-json-input > verification/standard-input.json
```

**手动上传到 OKLink**：
1. 打开 https://www.oklink.com/xlayer/address/0x1e58374A103BB37613586B79f7c9aA90fb1b6d26
2. 「Verify and Publish」→ Standard-Json-Input
3. Compiler: `v0.8.24` · Optimization: `enabled (200 runs)`
4. Constructor args: `0x000000000000000000000000779Ded0c9e1022225f8E0630b35a9b54bE713736`
5. 上传 JSON 文件 → 提交

---

## 接口概览

### Write

```solidity
function summon(uint8 typeIdx, string nickname, string quote) external;
function deposit(uint128 amount) external;
function withdraw(uint128 amount) external;
function challenge(address defender, uint128 amount) external returns (address winner);
```

### Read

```solidity
function hasSummoned(address user) external view returns (bool);
function getPet(address user) external view returns (Pet memory);
function getVault(address user) external view returns (Vault memory);
function getBalance(address user) external view returns (uint128);
function getWinRate(address user) external view returns (uint8);
function getBattle(uint256 battleId) external view returns (BattleLog memory);
function getUserBattles(address user, uint256 offset, uint256 limit) external view returns (BattleLog[] memory);
function getRecentBattles(uint256 offset, uint256 limit) external view returns (BattleLog[] memory);
function getProtocolStats() external view returns (uint256 totalSummoned, uint256 totalBattles, uint256 totalVolume);
function getRarity(uint8 typeIdx) external view returns (uint16);
function getChallengeableTargets(uint128 myStake, uint256 offset, uint256 limit) external view returns (address[] memory);
```

### Constants

```solidity
uint128 public constant MIN_STAKE_PER_BATTLE = 1e4;   // 0.01 USDT
uint8   public constant MAX_PERSONA_TYPE     = 7;     // 0..7 共 8 型
uint256 public constant MAX_QUOTE_LENGTH     = 64;    // bytes
uint256 public constant MAX_NICKNAME_LENGTH  = 32;    // bytes
```

### Errors

```solidity
error NotSummoned(address user);
error AlreadySummoned();
error InsufficientVaultBalance(uint128 has, uint128 want);
error AmountBelowMin(uint128 amount, uint128 min);
error CannotChallengeSelf();
error InvalidPersonaType(uint8 typeIdx);
error InvalidQuoteLength(uint256 length);
error InvalidNicknameLength(uint256 length);
error SoulboundNotTransferable();
error InvalidTokenAddress();
```

---

## 文件结构

```
cipherpet-contract/
├── src/
│   ├── CipherPetCore.sol         # 主合约（v2）
│   └── ICipherPetCore.sol        # 接口 + structs + errors + events
├── test/
│   ├── CipherPetCore.t.sol       # 31 单元测试
│   ├── Invariant.t.sol           # 2 fuzz invariant（资金守恒 + count 稳定）
│   └── MockUSDT.sol              # 本地 ERC-20 mock
├── script/
│   ├── Deploy.s.sol              # 通用部署（部署 MockUSDT + Core，用于 testnet）
│   ├── DeployMainnetV2.s.sol     # mainnet 专用（复用真 USDT）
│   └── SmokeTest.s.sol           # 部署后端到端冒烟
├── DESIGN.md                     # 完整设计文档
├── foundry.toml
├── remappings.txt
└── .env.example                  # 环境变量模板
```

---

## 生态

| 仓库 | 用途 |
|------|------|
| [0xsoul.fun](https://0xsoul.fun) | Dashboard（Vercel · React + Vite） |
| [zerox-soul-plugin](https://github.com/dkypooh/zerox-soul-plugin) | Claude Code Plugin（AI Agent 接入） |
| Payment Worker | Cloudflare Worker · 0 Gas Mint + USDT 启动彩蛋（OnChainOS x402 兼容） |

---

## 协议

MIT License · 见 [LICENSE](./LICENSE)

---

## 贡献

PR welcome. 改动需通过 `forge test`（含 fuzz invariant）。

发现安全漏洞请发邮件至项目方私下沟通，**不要直接开 issue 公开披露**。
