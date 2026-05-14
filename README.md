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
| **CipherPetCore v3** | [`0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e`](https://www.oklink.com/xlayer/address/0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e) |
| USDT (stake token) | [`0x779Ded0c9e1022225f8E0630b35a9b54bE713736`](https://www.oklink.com/xlayer/address/0x779Ded0c9e1022225f8E0630b35a9b54bE713736) |

部署时间: 2026-05-13（v3 对称 vault 升级）

历史版本：v2 [`0x1e58374A103BB37613586B79f7c9aA90fb1b6d26`](https://www.oklink.com/xlayer/address/0x1e58374A103BB37613586B79f7c9aA90fb1b6d26)（已停用，资产请迁移至 v3）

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

## v3 改动（vs v2）

| 维度 | v2 | v3 |
|---|---|---|
| `challenge()` 资金路径 | 挑战者押金外部 `safeTransferFrom`，赢家奖金外部 `safeTransfer` | **双方押金均从 vault 扣减、赢家奖金回 vault**（0 外部 token 调用） |
| 重入面 | challenge 路径仍有 2 笔外部调用 | **0 外部调用 → 0 重入面** |
| 资金池可观测性 | 仅靠 `USDT.balanceOf(core)` | 新增 `totalVaultLocked` 公开计数器 + `getPoolStatus()` 三元组（held / locked / surplus） |
| 审计事件 | 1 条 `BattleResolved` | 额外发 **3 条** `VaultBalanceChanged`（挑战者扣 / 防御者扣 / 赢家加），可链下精确重放 |
| 溢出守卫 | 依赖 0.8+ checked | 显式 `amount > type(uint128).max / 2` 拒绝（payout = amount × 2 防溢出） |
| 不变量 | 资金守恒 + 计数稳定 | 追加 `TotalVaultLockedMatchesSum` / `HeldGECounter` |

**为什么 v3**：v2 的 challenge 仍依赖外部 ERC20 调用，理论上对 fee-on-transfer / blacklist / 恶意 token 有暴露；v3 把 challenge 完全 vault-internal 化，结算路径不触碰 ERC20，唯一外部调用集中在 `deposit / withdraw`。

## v2 改动（vs v1）

| 维度 | v1 | v2 |
|---|---|---|
| `MIN_STAKE_PER_BATTLE` | 1 USDT (1e6) | **0.01 USDT (1e4)** —— 极低门槛 |
| `MAX_STAKE_PER_BATTLE` | 10 USDT | **删除**（无上限，靠经济原理约束） |
| `VAULT_CAP` | 1000 USDT | **删除**（无上限） |
| 错误码 | `AmountOutOfRange(amount, min, max)` | `AmountBelowMin(amount, min)` |
| 错误码 | `VaultCapExceeded(would, cap)` | 删除 |

---

## 安全审计

> 本节为审计方进入仓库前的简报。完整 spec 见 [DESIGN.md](./DESIGN.md)，漏洞上报流程见 [SECURITY.md](./SECURITY.md)。

### 审计范围

**In-scope（需审计）**

| 文件 | 说明 |
|---|---|
| `src/CipherPetCore.sol` | 主合约（~418 行 · 唯一含资产逻辑的文件） |
| `src/ICipherPetCore.sol` | 接口 / structs / errors / events |
| `script/DeployMainnetV3.s.sol` | mainnet 部署脚本（构造参数 + chainId 校验） |

**Out-of-scope**

- `test/`、`script/Deploy.s.sol`、`script/SmokeTest.s.sol`（不上生产）
- `lib/openzeppelin-contracts` v5.6.1、`lib/forge-std` v1.16.1（依赖原厂审计）

### 编译与部署信息

| 项 | 值 |
|---|---|
| Solidity | `0.8.24` · optimizer `enabled` (200 runs) · EVM `paris` · via_ir `false` |
| 网络 | X Layer mainnet · chainId `196`（OP-Stack rollup · 单 sequencer） |
| 主合约 | `0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e` |
| 押注代币 | XLayer USDT (USD₮0) `0x779Ded0c9e1022225f8E0630b35a9b54bE713736` · 6 decimals |
| Admin / Upgrade | **均无** · 部署后参数 immutable，0 个 owner-only 函数 |
| 协议费 | **0**（合约不留任何利润，纯 P2P 中转） |

### 已有安全机制（请审计方逐项验证）

| 维度 | 实现 |
|---|---|
| **重入防护** | `deposit / withdraw / challenge` 均 `nonReentrant` + CEI 模式 |
| **整数安全** | Solidity 0.8+ checked arithmetic · `uint128` 上限 ≈ 3.4e38 >> USDT 总流通 |
| **Soulbound** | `_update` override 拦截 `from!=0 && to!=0` · `approve / setApprovalForAll` 显式 revert |
| **ERC-20 兼容** | 全程 `SafeERC20.safeTransfer / safeTransferFrom` |
| **资金守恒** | invariant fuzz：`USDT.balanceOf(core) >= Σ vault.balance` |
| **计数稳定** | invariant fuzz：`totalSummoned == _allSummoned.length` |
| **View DoS 防护** | `getUserBattles / getRecentBattles / getChallengeableTargets` 均带 `offset/limit` |
| **零信任** | 无 owner / 无 Pausable / 无 Timelock / 无 Proxy |

### 测试覆盖

详见 [AUDIT-READINESS.md](./AUDIT-READINESS.md) · 完整方案 [TEST-PLAN.md](./TEST-PLAN.md)

```
forge test                                # 11 套件 · 111 tests · ALL PASS · ~4s
FOUNDRY_PROFILE=strict forge test \
  --match-path "test/invariant/*"         # 8 invariants × 4096 × 200 = 819,200 调用 · 0 reverts
forge test --match-path "test/fork/*"     # 5 mainnet fork e2e · 真实 USD₮0
```

| 维度 | 数值 |
|---|---|
| 默认档 | **111/0/0** (passed/failed/skipped) |
| 严格档 invariant | **819,200 调用 · 0 reverts**（`fail_on_revert=true`） |
| Fork e2e | **5/5**（XLayer mainnet 真实 USD₮0） |
| 行覆盖 | **100.00%** (156/156) |
| 分支覆盖 | **100.00%** (25/25) |
| 函数覆盖 | **100.00%** (23/23) |

**核心不变量**（INV-1 ~ INV-12）：

- `totalVaultLocked == Σ _vaults[u].balance`（强等式）
- `USDT.balanceOf(core) ≥ totalVaultLocked`（偿付能力）
- `Δ(totalVaultLocked) == 0` after challenge（资金池净零）
- USD₮0 无 fee-on-transfer / rebase（fork 验证）

### 需要审计的重点议题

#### A. 链上随机（最高优先级）

```solidity
seed = keccak256(challenger, defender, amount, blockhash(N-1), timestamp, prevrandao, battleId)
winner = (uint256(seed) & 1) == 0 ? defender : challenger
```

- **可预演 / grinding**：challenger 可在签名前以 `eth_call` 模拟 —— 输则不发、赢则发，循环到必赢（仅付 RPC + 失败 tx 的 gas）。需要审计方给出经济攻击 PoC：在 XLayer gas 价格下，攻击者把胜率从 50% 拉到 X% 的实际成本。
- **sequencer 抢跑**：X Layer 单 sequencer 可观测 mempool 并预模拟，理论上可调序谋利。50/50 PvP 场景操纵上限请审计方书面确认。
- **是否建议引入** commit-reveal 或 VRF（Pyth / Chainlink）—— 若团队接受 trade-off，希望以书面 risk acceptance 形式记录。

#### B. Soulbound 不可逃逸

- `_update` 只以 `from != address(0) && to != address(0)` 拦截 transfer —— 需确认覆盖 OZ v5 全部 transfer 路径（含 `safeTransferFrom` 重载、未来 OZ 升级潜在新路径）。
- 内部 `_approve / _setApprovalForAll` 是否会被其他继承函数间接调用绕过。
- **无 burn**：合约不暴露任何销毁路径，是 feature；请审计确认确实不可达。

#### C. CEI 与跨函数重入

- `summon` 未标 `nonReentrant`，且 `_safeMint` 会回调 `onERC721Received` —— 审计需评估回调中跨函数副作用（`_summoned[msg.sender] = true` 已置位先于 mint，理论上 safe，但希望书面确认）。
- `challenge` 内 `safeTransferFrom(challenger)` 排在 effects 之后、winner 派奖之前 —— allowance 不足整笔 revert，但希望审计 walk through ordering 边界。
- **XLayer USDT (USD₮0) 兼容性**：是否存在 fee-on-transfer / rebase / blacklist 行为，若有则会打破 `invariant_VaultSolvency`。

#### D. 整数 / cast 安全

- `VaultBalanceChanged(..., int128 delta)` 中 `int128(amount)` 隐式 cast：当 `amount > 2^127-1` 会变负值（USDT 6 decimals 下实际不可达，但缺少显式 safe cast）。
- `payout = amount * 2`：`uint128` × 2，溢出由 0.8+ checked 自动 revert，但希望审计确认任何 `amount` 入口都不会路径绕过此 check。

#### E. View / 存储增长

- `_allSummoned`（全局）与 `_userBattles[user]`（按用户）数组**无限增长**、无 prune 机制。
- `getChallengeableTargets` 线性扫描全量 summoned —— view-only，不会 grief 链上写入，但需确认前端在用户量上规模化后是否可能 OOG。

#### F. 经济不变量

已通过 fuzz 验证 `contract balance >= Σ vault.balance`。希望审计补充更严格的等式不变量证明：

```
∀ challenge: Δ(contract USDT) ∈ {0, -2·amount}
∀ deposit:   Δ(contract USDT) == +amount
∀ withdraw:  Δ(contract USDT) == -amount
任意时刻：contract balance == Σ vault.balance（恒等而非 ≥）
```

#### G. 不可升级 / 无 admin 的影响范围

部署后无 Pausable、无 Timelock、无 Upgrade Proxy。**任何 Medium+ 漏洞 = 必须重新部署 + 迁移用户资产**。请审计方在严重度评分时显式按"无热修"口径打分。

### 已声明的设计取舍（非漏洞）

| 取舍 | 理由 |
|---|---|
| 链上随机不抗 sequencer 操纵 | 50/50 PvP 操纵收益有限，团队接受 |
| 无 admin / 不可升级 | trust-minimization 优先于运维便利 |
| Soulbound 永久不可转 / 不可 burn | 协议核心 feature，非缺陷 |
| 无 stake / vault 上限（v2 移除） | 靠 ERC-20 总量 + `uint128` 自然约束 |

### 漏洞上报

请走 [SECURITY.md](./SECURITY.md) 私下渠道，**不要**在 GitHub Issue / PR 公开披露。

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
forge script script/DeployMainnetV3.s.sol:DeployMainnetV3 \
  --rpc-url $XLAYER_RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast --slow
```

---

## 链上验证（OKLink Source Code Verification）

**导出 standard JSON input**：

```bash
mkdir -p verification
forge verify-contract 0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e \
  src/CipherPetCore.sol:CipherPetCore \
  --chain 196 \
  --show-standard-json-input > verification/standard-input-v3.json
```

**手动上传到 OKLink**：
1. 打开 https://www.oklink.com/xlayer/address/0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e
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
│   ├── CipherPetCore.sol         # 主合约（v3 · symmetric vault）
│   └── ICipherPetCore.sol        # 接口 + structs + errors + events
├── test/
│   ├── CipherPetCore.t.sol       # 36 单元测试
│   ├── Invariant.t.sol           # 4 fuzz invariant（资金守恒 + 计数稳定 + totalVaultLocked 一致性）
│   └── MockUSDT.sol              # 本地 ERC-20 mock
├── script/
│   ├── Deploy.s.sol              # 通用部署（部署 MockUSDT + Core，用于 testnet）
│   ├── DeployMainnetV2.s.sol     # v2 历史脚本（已停用，保留供参考）
│   ├── DeployMainnetV3.s.sol     # mainnet 专用（复用真 USDT）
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
