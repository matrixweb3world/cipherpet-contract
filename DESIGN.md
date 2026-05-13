# CipherPetCore — 合约设计 spec

> **v0.7 FINAL（已锁定）** · 2026-05-11
> 部署目标：XLayer 主网（chainId 196）
> 架构：ICipherPetCore 接口 + CipherPetCore 实现
> 范围：**Vault + 即时 1v1 PvP**（纯 50/50 链上随机 · 零协议费 · 完整 view 查询）
> Winner 拿走 2X 全部，平台一分钱不抽

## 🔒 锁定参数（不可改 immutable）

| 参数 | 值 |
|------|---|
| `stakeToken` | **USDT**（XLayer 原生） |
| `minStakePerBattle` | **1 USDT** (1e6) |
| `maxStakePerBattle` | **10 USDT** (10e6) |
| `vaultCap` | **1000 USDT** (1000e6) |
| `Pet soulbound` | **true** — 不可转 / 不可卖 |
| `challenger 必须已召唤 Pet` | **true** |
| `challenger 上限` | 同 `maxStakePerBattle` = 10 USDT |
| 协议费 | **0**（零抽成） |
| Admin 函数 | **0 个**（无 owner / no upgrade） |

## 0. 一句话定位

> **合约 = Vault + 即时 1v1 PvP 引擎**（终极极简版）
>
> 两件事：① **个人 Vault** 余额（存提单一稳定币）· ② **即时挑战**（B 挑战 A，链上 50/50 随机即时分胜负）
>
> 完全无信任 · 完全无中间状态 · **一笔 tx 完成挑战 + 结算**。
>
> **平台零抽成**——合约纯粹是 P2P 中转站，赢家拿走 2X 全部。
>
> 不做（明确放到 Phase 2）：协议费、referrer、Pet 加权、稀有度奖金、token 切换、跨链。

## 0.5 PvP 游戏机制（你定义的 3 条）

| 你的需求 | 合约实现 |
|--------|--------|
| **(a) 玩家 A 拥有一定的余额** | `vaults[A].balance`（A 先 deposit 到合约） |
| **(b) 玩家 B 发起挑战，挑战金额 ≤ A 的余额** | `challenge(A, amount)`，require `amount <= vaults[A].balance` |
| **(c) 通过链上数据 + 时间戳，随机比大小** | 一笔 tx 内合约用 `keccak256(blockhash + timestamp + prevrandao + nonce)` 立刻分出胜负 |

## 0.6 核心机制速查

| 概念 | 说明 |
|------|------|
| **Vault** | 每地址一个 vault，存 USDT，作为"被挑战时的押注池" |
| **deposit / withdraw** | 玩家自己管理 vault 余额 |
| **challenge(A, X)** | B 出 X USDT，从 A 的 vault 划 X USDT，立刻分胜负 |
| **Winner 选择** | `keccak256(A, B, amount, blockhash, timestamp, prevrandao, nonce) & 1` → **纯 50/50** |
| **协议费** | **0**（合约不抽成） |
| **赢家收益** | **2X**（赢 X，自己的 X 安全） |
| **输家损失** | -X |

## 0.7 单笔挑战的资金流

```
B 钱包                    合约                   A.vault 余额
  │                        │                       │
  │── transferFrom X ──────▶                       │
  │                        │── 划走 X ─────────────│
  │                        │                       │
  │           [合约 keccak256 → 0 or 1]            │
  │                        │                       │
  │       ┌────────────────┴──────────────┐        │
  │       │                               │        │
  │  A 赢 → 2X 进 A.vault             B 赢 → 2X transfer 给 B
  │       │                               │        │
  │       └────── 没有抽成 ─────────────────┘        │
```

**关键**：
- A 不需要操作。被挑战、被赢/被输都在一笔 tx 内完成
- A 想退出，调 `withdraw()` 把余额取回即可
- **合约不持有任何"利润"**，纯 P2P 中转

---

## 0.8 ⭐ 合约能力清单（最高层 spec，无代码）

合约对外提供 **3 类能力**，共 **17 项**。所有能力都是合约**自己**完成，无外部依赖。

### A. 身份能力（Identity）— 2 项

| 能力 | 输入 | 输出 | 备注 |
|------|------|------|------|
| **A1 召唤 Pet** | 用户地址 + 选择的 Persona 类型 + slogan | Pet 创建成功事件 | 每地址一次，不可重置 |
| **A2 查询身份** | 任意地址 | Pet 完整信息 (typeIdx, summonedAt, quote) | 用于 Dashboard 显示 |

### B. 资金能力（Vault）— 4 项

| 能力 | 输入 | 输出 | 备注 |
|------|------|------|------|
| **B1 充值** | USDT 数量 | vault 余额更新 | 用户预先 approve 一次 USDT |
| **B2 提现** | USDT 数量 | vault 余额减少，USDT 转回用户 | 任意时刻可取 |
| **B3 查询余额** | 任意地址 | 当前 vault 余额 | 公开数据 |
| **B4 查询胜负战绩** | 任意地址 | wins + losses + lastUpdated | 累计历史 |

### C. PvP 能力（Battle）— 8 项

| 能力 | 输入 | 输出 | 备注 |
|------|------|------|------|
| **C1 发起挑战** | 目标地址 + 押注金额 | winner 立即返回 + 资金分配完成 | 一笔 tx 闭环 |
| **C2 链上随机决胜** | 自动（在 C1 内调用） | 50/50 随机结果 | 用 blockhash + prevrandao |
| **C3 查询单场记录** | battleId | 完整 BattleLog | 公开 |
| **C4 查询某地址全部战斗 ID** | 地址 | 所有相关 battleId 列表 | 含主动 + 被动 |
| **C5 分页查询某地址战斗历史** | 地址 + offset + limit | BattleLog 数组 | DApp 列表 |
| **C6 查询全局最近战斗** | offset + limit | BattleLog 数组 | 滚动展示 |
| **C7 计算胜率** | 地址 | 胜率百分比 (0–100) | 派生数据 |
| **C8 列出可挑战目标** | 我打算押的金额 + 分页 | 余额 ≥ 该金额的地址列表 | 前端"打谁"页 |

### D. 全局统计能力 — 3 项

| 能力 | 输入 | 输出 | 备注 |
|------|------|------|------|
| **D1 协议总览** | （无） | totalSummoned + totalBattles + totalVolume | Dashboard 顶栏 |
| **D2 Persona 稀有度** | typeIdx (0-7) | 该型占比 bps | 展示用 |
| **D3 检查地址是否已召唤** | 地址 | bool | 前端判断"是否第一次访问" |

---

### 能力调用规则（谁可以调）

| 谁 | 能调哪些能力 |
|---|------------|
| **任何地址（read-only）** | A2, B3, B4, C3, C4, C5, C6, C7, C8, D1, D2, D3 |
| **任何地址（write）** | A1（一次性）, B1, B2, C1（前提：已召唤过 Pet） |

→ **没有 admin / owner / oracle 角色**。合约对所有人完全平等。

---

### 数据持久化承诺（合约保证保存）

| 数据 | 用途 | 永久性 |
|------|------|------|
| Pet 信息（每地址一份） | 身份 | 永久 |
| Vault 余额 + 战绩 | 资金 + 战绩 | 永久 |
| BattleLog（每场 PvP） | 历史回放、胜率计算、Dashboard 展示 | 永久（链上不可删） |
| userBattles[] 映射 | 快速查询某地址战斗 | 永久 |

→ 任何用户的胜率、历史挑战、对手关系，**永远可被任何人查询**。

---

## 0.9 接口抽象（spec 层，非实现）

合约暴露**3 类共 16 个方法** + **3 个 event** + **6 个 error**。

### Data types

```solidity
struct Pet {
    address owner;
    uint8   typeIdx;      // 0–7 Persona
    uint32  summonedAt;
    string  quote;        // ≤ 64 char slogan
}

struct Vault {
    uint128 balance;      // USDT 6 decimals
    uint64  lastUpdated;
    uint32  wins;
    uint32  losses;
}

struct BattleLog {
    uint256 id;
    address challenger;
    address defender;
    uint128 amount;
    address winner;
    uint64  timestamp;
    uint64  blockNumber;
}
```

### Write 接口（4 个用户函数 + 0 个 admin）

```solidity
interface ICipherPetCore {

    // ===== Pet 召唤 =====

    /// @notice 召唤本人 Pet（每地址唯一一次）
    /// @param typeIdx Persona 类型索引（0–7）
    /// @param quote 个人 slogan（≤ 64 字符）
    function summon(uint8 typeIdx, string calldata quote) external;

    // ===== Vault 管理 =====

    /// @notice 存 USDT 到 vault（首次需 approve）
    /// @param amount USDT 数量（6 decimals）
    function deposit(uint128 amount) external;

    /// @notice 从 vault 取回 USDT
    /// @param amount USDT 数量
    function withdraw(uint128 amount) external;

    // ===== PvP 挑战 =====

    /// @notice B 挑战 A，一笔 tx 完成押注 + 随机 + 结算
    /// @param defender A 的地址
    /// @param amount 押注金额（≤ A 的 vault 余额，且在 min/max 区间）
    /// @return winner 胜者地址
    function challenge(address defender, uint128 amount)
        external
        returns (address winner);
}
```

### View 接口（10 个查询，DApp / Plugin 直接调用）

```solidity
interface ICipherPetCoreView {

    // ===== Pet 查询 =====

    /// @notice 查询任意地址的 Pet 基本信息
    function getPet(address user) external view returns (Pet memory);

    /// @notice 检查是否已召唤
    function hasSummoned(address user) external view returns (bool);

    // ===== Vault 查询 =====

    /// @notice 查询 vault 余额 + 胜负战绩
    function getVault(address user) external view returns (Vault memory);

    /// @notice 查询余额（最常用，前端 polling 用）
    function getBalance(address user) external view returns (uint128);

    /// @notice 查询胜率（0–100，按战绩计算；无战绩返 50）
    /// @return winRate 胜率百分比
    function getWinRate(address user) external view returns (uint8 winRate);

    // ===== Battle 历史查询 =====

    /// @notice 查询单条战斗记录
    function getBattle(uint256 battleId) external view returns (BattleLog memory);

    /// @notice 查询某地址的全部战斗 ID（含主动挑战 + 被挑战）
    function getUserBattleIds(address user) external view returns (uint256[] memory);

    /// @notice 分页查询某地址的战斗历史
    function getUserBattles(address user, uint256 offset, uint256 limit)
        external view returns (BattleLog[] memory);

    /// @notice 全局最近 N 场战斗（Dashboard 滚动展示用）
    function getRecentBattles(uint256 offset, uint256 limit)
        external view returns (BattleLog[] memory);

    // ===== 全局统计 =====

    /// @notice 全协议聚合数据
    function getProtocolStats() external view returns (
        uint256 totalSummoned,
        uint256 totalBattles,
        uint256 totalVolume       // 累计成交量（含所有 challenge 双边）
    );

    /// @notice 列出 vault 余额 >= myStake 的可挑战目标
    /// @param myStake 我打算押的金额
    /// @return targets 可挑战地址列表（分页）
    function getChallengeableTargets(uint128 myStake, uint256 offset, uint256 limit)
        external view returns (address[] memory targets);
}
```

### Events

```solidity
/// @notice Pet 召唤成功
event PetSummoned(address indexed user, uint8 typeIdx, uint32 summonedAt);

/// @notice Vault 余额变动（deposit / withdraw / 被挑战）
event VaultBalanceChanged(address indexed user, uint128 newBalance, int128 delta);

/// @notice PvP 结果
event BattleResolved(
    uint256 indexed battleId,
    address indexed challenger,
    address indexed defender,
    uint128 amount,
    address winner
);
```

### Custom Errors（Solidity ^0.8.4）

```solidity
error NotSummoned(address user);          // 未召唤 Pet 就操作
error AlreadySummoned();                  // 重复召唤
error InsufficientVaultBalance(uint128 has, uint128 want);
error AmountOutOfRange(uint128 amount, uint128 min, uint128 max);
error VaultCapExceeded(uint128 wouldBe, uint128 cap);
error CannotChallengeSelf();
```

---

## 0.9 调用流程（DApp / Plugin 视角）

```text
// Plugin 在 Claude Code 内 (TypeScript via viem)

import { createPublicClient, createWalletClient, http } from 'viem';
import { abi } from './CipherPetCore.abi.json';

const CONTRACT = '0x...';
const USDT = '0x...';

// 1. 召唤
await wallet.writeContract({
  address: CONTRACT,
  abi,
  functionName: 'summon',
  args: [typeIdx, quote]
});

// 2. Approve USDT 一次（永久）
await wallet.writeContract({
  address: USDT,
  abi: erc20Abi,
  functionName: 'approve',
  args: [CONTRACT, 2n ** 256n - 1n]  // max approve
});

// 3. Deposit
await wallet.writeContract({
  address: CONTRACT,
  abi,
  functionName: 'deposit',
  args: [parseUnits('10', 6)]
});

// 4. Challenge（一笔 tx 完事）
const { request } = await client.simulateContract({
  address: CONTRACT,
  abi,
  functionName: 'challenge',
  args: [targetAddr, parseUnits('5', 6)]
});
const txHash = await wallet.writeContract(request);
// 链上 receipt 解析 BattleResolved event → winner

// 5. 查询（DApp 显示用）
const pet = await client.readContract({
  address: CONTRACT, abi, functionName: 'getPet', args: [user]
});
const winRate = await client.readContract({
  address: CONTRACT, abi, functionName: 'getWinRate', args: [user]
});
const battles = await client.readContract({
  address: CONTRACT, abi, functionName: 'getUserBattles', args: [user, 0n, 20n]
});
```

---

## 一、设计原则

| 原则 | 落地方式 |
|------|--------|
| **极简状态** | 只存核心属性，重数据用 hash 上链 + 链下 IPFS/链下 indexer |
| **Service Provider 友好** | 关键写操作支持"代理签名"（用户签 EIP-712，Provider 上链）→ Gasless 体验 |
| **Oracle 可信** | PK 结果由可信 oracle（CipherPet 团队地址）提交，未来可迁至 Chainlink |
| **可升级路径** | 用 Proxy + Implementation 模式（OpenZeppelin Upgradeable），但 MVP 第一版可不上 |
| **DApp 友好 view** | 所有读取数据通过 view 函数暴露，无需 indexer 也能跑 Dashboard |

---

## 二、数据流（OnChainOS CLI ↔ Plugin ↔ 合约 ↔ DApp）

```
┌──────────────────────────────────────────────────────────────┐
│  Step 1: 用户在 Claude Code 触发 /cipherpet-summon            │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 2: Plugin 调用 OnChainOS CLI 创建/读取地址              │
│                                                              │
│    onchainos wallet create  →  生成新 XLayer 地址（TEE 钱包）│
│      OR                                                      │
│    用户提供已有地址                                          │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 3: Plugin 调 OnChainOS CLI 拉链上数据                  │
│                                                              │
│    okx-wallet-portfolio.get(address)                         │
│    okx-dex-market.getStats(address)                          │
│    okx-dex-signal.checkLeaderboard(address)                  │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 4: Plugin 5 道问答 + 链上数据 → 派生 Persona            │
│                                                              │
│    规则引擎打分 + LLM slogan = PetData                       │
│    {typeIdx, level, stats, quote, profileHash}               │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 5: 同步到合约（两种路径）                              │
│                                                              │
│   Path A (Self): 用户钱包直接调 summon()                     │
│   Path B (Sponsored): 用户签 EIP-712, Provider 代付 gas      │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 6: 合约存储 PetData + emit Summoned event              │
└──────────────────────────────────────────────────────────────┘
                          ↓
┌──────────────────────────────────────────────────────────────┐
│  Step 7: DApp 通过 RPC 读 view 函数 → 渲染 cipher.pet/u/...  │
└──────────────────────────────────────────────────────────────┘
```

---

## 三、合约状态（State Variables）

### 3.1 ERC-721 标准（继承）
- `_name` = "CipherPet"
- `_symbol` = "CIPHER"
- `_tokenURIs` (storage by tokenId)

### 3.2 业务状态

```text
struct PetData {
    address owner;            // 拥有者地址（同时是查询主键）
    uint8   typeIdx;          // 0–7（前 4 个 MVP live，后 4 个 Phase 2）
    uint8   level;            // 1–100
    uint32  summonedAt;       // unix timestamp
    bytes32 profileHash;      // 链下完整画像 JSON 的 keccak256 hash
    string  quote;            // ≤ 64 字符
    uint32  wins;             // 累计胜场
    uint32  losses;           // 累计败场
    uint32  reputation;       // 0-100
    uint64  okbEarned;        // 累积 OKB（最小单位）
    bool    isPhase2Type;     // 是否解锁的 Phase 2 type（限频用）
}

struct Vault {
    uint128 balance;        // 当前可被挑战的余额（USDT 6 decimals）
    uint64  lastUpdated;    // 最近一次 deposit / withdraw / 被挑战
    uint32  wins;           // 历史胜场（含主动挑战胜 + 被挑战胜）
    uint32  losses;         // 历史败场
}

struct BattleLog {
    uint256 id;
    address challenger;     // B
    address defender;       // A
    uint128 stakeAmount;    // 双方各 stakeAmount，奖池 2×stakeAmount
    address winner;
    uint64  blockNumber;    // 决胜区块号（用于复现 score 计算）
    uint64  timestamp;
}
```

### 3.3 全局映射

| Mapping | Key | Value | 用途 |
|---------|-----|-------|------|
| `pets` | `address` | `PetData` | 主映射，1 地址 1 Pet |
| `petTokenId` | `address` | `uint256` | 反向查 ERC-721 tokenId |
| `vaults` | `address` | `Vault` | 每地址的 vault 余额 |
| `battleLog` | `uint256` (battleId) | `BattleLog` | 历史 PvP 记录（用于 Dashboard 回放） |
| `userBattles` | `address` | `uint256[]` | 用户参与过的 battle ID 列表 |
| `tokenWhitelist` | `address` | `bool` | 允许的 ERC-20 token（默认 USDC + USDT） |
| `petTypeCount` | `uint8` (typeIdx) | `uint32` | 每型 Pet 数量（仅用于 view 函数显示稀有度） |

### 3.4 全局变量

```text
uint256  public  nextBattleId;       // 下一个 battle 日志 ID
uint256  public  totalSummoned;      // 总召唤数（同 ERC-721 totalSupply）
address  public  immutable stakeToken; // 单一 token，部署时定（USDT 或 USDC）
uint128  public  maxStakePerBattle;  // 单笔挑战最大额度（默认 10e6 = 10 USDT）
uint128  public  minStakePerBattle;  // 单笔最小额度（默认 1e6 = 1 USDT）
uint128  public  vaultCap;           // vault 余额上限（默认 1000e6 = 1000 USDT，防囤积）
bool     public  paused;             // 紧急停机
```

---

## 四、函数签名（仅 spec，无实现）

### 4.1 召唤 / 注册 Persona

#### `summon(uint8 typeIdx, string quote, bytes32 profileHash) external`
- **调用者**：任意已注册地址（自己付 gas）
- **要求**：调用者还未召唤过 Pet（pets[msg.sender].owner == 0）
- **逻辑**：
  - 创建 PetData
  - mint ERC-721 给 msg.sender（tokenId = totalSummoned + 1）
  - emit `Summoned(address indexed user, uint8 typeIdx, uint256 tokenId)`

#### `summonFor(address user, uint8 typeIdx, string quote, bytes32 profileHash, bytes calldata signature) external`
- **调用者**：Service Provider（CipherPet 项目方钱包），代付 gas
- **要求**：`signature` 是 user 对 EIP-712 message 的签名（防伪造）
- **逻辑**：验证签名 → 同上流程，但 mint 给 user 而非 msg.sender
- emit `Summoned` + emit `Sponsored(address provider, address user)`

#### `updateProfile(bytes32 newProfileHash, string newQuote) external`
- **调用者**：自己（已召唤过）
- **逻辑**：更新 profile 数据，不动 typeIdx/level（防作弊）
- emit `ProfileUpdated`

---

### 4.2 Vault 管理（玩家自管资金）

#### `deposit(uint128 amount) external`
- **调用者**：任何已召唤的玩家
- **要求**：
  - `vaults[msg.sender].balance + amount <= vaultCap`（防囤积）
  - 已对合约 approve `>= amount`
- **逻辑**：
  - `IERC20(stakeToken).transferFrom(msg.sender, address(this), amount);`
  - `vaults[msg.sender].balance += amount;`
  - `vaults[msg.sender].lastUpdated = uint64(block.timestamp);`
  - emit `Deposited(msg.sender, amount, newBalance)`

#### `withdraw(uint128 amount) external`
- **调用者**：自己
- **要求**：`vaults[msg.sender].balance >= amount`
- **逻辑**：
  - `vaults[msg.sender].balance -= amount;`
  - `IERC20(stakeToken).transfer(msg.sender, amount);`
  - emit `Withdrawn(msg.sender, amount, newBalance)`

#### `getVault(address user) external view returns (Vault)`
- 查任意人的 vault 余额（公开）

---

### 4.3 即时 PvP 挑战 ⭐ 核心游戏机制

#### `challenge(address defender, uint128 amount) external returns (address winner)`
- **调用者**：B（挑战者，已召唤过 Pet）
- **要求**：
  - B != defender
  - `pets[defender].owner != 0`（A 必须已召唤）
  - `vaults[defender].balance >= amount`（A 的 vault 够扣）
  - `amount >= minStakePerBattle && amount <= maxStakePerBattle`
  - B 已对合约 approve `>= amount`
- **执行（一笔 tx 内完成全部）**：

```text
1. 收 B 的 stake:
   IERC20(stakeToken).transferFrom(B, address(this), amount);

2. 从 A 的 vault 划等额:
   vaults[defender].balance -= amount;
   vaults[defender].lastUpdated = block.timestamp;

3. 总奖池 = 2 * amount

4. 链上随机算 winner（见 4.3.1）

5. 资金分配（总池 = 2X）:
   protocolFee  = 2X * 5%
   winnerPayout = 2X - protocolFee  = 1.9X

6. 派发:
   - if winner == defender (A):
       vaults[defender].balance += winnerPayout;   // 入 A 的 vault
   - if winner == challenger (B):
       IERC20(stakeToken).transfer(B, winnerPayout); // 直接给 B
   - IERC20(stakeToken).transfer(feeCollector, protocolFee);

7. 战绩更新:
   vaults[winner].wins++;
   vaults[loser].losses++;

8. 写 BattleLog:
   battleLog[nextBattleId] = BattleLog(...);
   userBattles[B].push(nextBattleId);
   userBattles[defender].push(nextBattleId);
   nextBattleId++;

9. emit BattleResolved(battleId, B, defender, amount, winner);
```

**关键点**：**一笔 tx 完成挑战 + 结算**。无中间状态，无 deadline，无 oracle，无 referrer 计算。返回 winner 地址供前端直接显示。

---

### 4.3.1 Winner 计算公式（纯 50/50 链上随机）

```text
seed = keccak256(abi.encodePacked(
    challenger,                          // B 地址
    defender,                            // A 地址
    amount,                              // 押注金额
    blockhash(block.number - 1),         // 前一区块 hash
    block.timestamp,                     // 当前时间戳
    block.prevrandao,                    // PoS 随机源（EIP-4399）
    nextBattleId                         // 单调递增 nonce（防重）
));

// 纯 50/50：keccak256 最低位决定胜负
winner = (uint256(seed) & 1) == 0 ? defender : challenger;
```

**为什么这样设计**：
- ✅ **完全链上 · 完全公平**：纯 50/50，没有 Pet 加权，新手老手机会均等
- ✅ **不可预测**：`block.prevrandao` 是 PoS 安全随机源（EIP-4399）
- ✅ **不可重放**：`nextBattleId` 单调递增，相同参数不会得到相同结果
- ✅ **抗矿工操纵**：需要同时控制 `prevrandao` + `blockhash`，6000 USDT 以下奖池不值得
- ✅ **极简**：少一个加权公式，少 20 行 Solidity，少一片审计盲区

### 4.2.x 状态机汇总（v0.3 Challenge Pool）

```
              createChallenge
                    │
                    ▼ A 押 stakeAmount
              ┌──────┐
              │ Open │ ◀────────┐
              └──┬─┬─┘          │
                 │ │            │
        joinChallenge           │  (未满员，可继续加入)
                 │ │            │
                 │ └────────────┘
                 │
        满员 OR deadline 到
                 │
       ┌─────────┴─────────┐
       │                   │
       ▼                   ▼
    ┌───────┐         ┌─────────┐
    │Locked │         │  Open   │ (deadline 已过)
    └───┬───┘         └────┬────┘
        │                  │
        │     settleChallenge (任何人调)
        │                  │
        └────────┬─────────┘
                 │
        合约自己用链上数据算 winner
                 │
                 ▼
            ┌────────┐
            │Settled │ (终态)
            └────────┘

特殊路径：
  Open ── 无人加入 + deadline 到 / creator 主动 ──> Cancelled (退款，终态)
```

**关键设计**：满员**或**截止时间到都可结算。状态机简洁、自治、无 oracle。

---

### 4.4 View 函数（DApp 直接调用）

| 函数 | 返回 | 用途 |
|------|------|------|
| `getPet(address user)` | `PetData` | 用户 Pet 完整数据 |
| `getPetByTokenId(uint256 tokenId)` | `PetData` | ERC-721 反查 |
| `getVault(address user)` | `Vault` | 用户 vault 完整数据（含余额 + 胜负战绩） |
| `getBattle(uint256 battleId)` | `BattleLog` | 单次 PvP 完整记录 |
| `getUserBattles(address user, uint256 offset, uint256 limit)` | `BattleLog[]` | 用户的 PvP 历史（分页） |
| `getRecentBattles(uint256 offset, uint256 limit)` | `BattleLog[]` | 全局最近 PvP（Dashboard 滚动展示） |
| `getProtocolStats()` | `(totalSummoned, totalBattles, totalVolume)` | 全局摘要 |
| `getRarity(uint8 typeIdx)` | `uint16` | 该型 Pet 占比 bps |
| `getChallengeableTargets(uint128 myStake, uint256 offset, uint256 limit)` | `address[]` | 列出 vault 余额 >= myStake 的目标（前端"可挑战列表"） |
| `getLeaderboard(uint8 sortBy, uint256 limit)` | `address[]` | 排行榜：wins/level/okbEarned |
| `getInvitees(address ref, uint256 offset, uint256 limit)` | `address[]` | 某人邀请的所有用户 |
| `getRarity(uint8 typeIdx)` | `uint16` | 该型 Pet 比例 bps（如 500 = 5%） |
| `getProtocolStats()` | `(totalSummoned, totalBattles, totalTvl)` | 万神殿概览 |

---

### 4.5 管理 / Admin

| 函数 | 调用者 | 说明 |
|------|------|------|
| （无 admin 函数） | — | v0.7 MVP 所有配置（minStake / maxStake / vaultCap）**部署时 immutable**，永远不变 |

→ 真正的"无信任"：合约部署后**没有任何人可以改参数**。如果未来要升级，部署新合约。

---

## 五、Events（DApp / indexer 监听）

```text
event Summoned(address indexed user, uint8 typeIdx, uint256 tokenId, bytes32 profileHash);
event Sponsored(address indexed provider, address indexed user, uint256 tokenId);
event ProfileUpdated(address indexed user, bytes32 newProfileHash);

event PetSummoned(address indexed user, uint8 typeIdx, uint32 summonedAt);
event VaultBalanceChanged(address indexed user, uint128 newBalance, int128 delta);
event BattleResolved(
    uint256 indexed battleId,
    address indexed challenger,
    address indexed defender,
    uint128 amount,
    address winner
);

// 无 admin events — 合约 0 个 admin 函数
```

---

## 六、访问控制

| 权限层 | 谁 | 能做什么 |
|------|----|---------|
| **anyone** | 任何地址 | 读全部 view 函数 |
| **summoned user** | 已召唤的地址 | summon（一次性） / deposit / withdraw / **challenge** |

**关键**：合约**0 个 admin 函数**。部署后参数 immutable，**完全自治、无 admin、无 oracle、无 keeper**。

---

## 六.五、x402 协议集成点（v0.5 MVP）

x402 是 Plugin/Dashboard 端在调合约前对用户展示的"付费信号灯"。合约本身不懂 HTTP。

| 用户动作 | x402 信号 | 合约调用 |
|---------|---------|--------|
| 首次召唤 | `X-Payment-Required: 0 OKB`（免费） | `summon()` |
| 存入 vault | `X-Payment-Required: <amount> USDT` | `deposit()` |
| 取出 vault | 无 402 | `withdraw()` |
| 发起 PvP | `X-Payment-Required: <amount> USDT` | `challenge(defender, amount)` |
| 结算 | 不存在（合约自动结算在 challenge 那笔 tx 内完成） | — |

**关键**：用户首次需对 stakeToken `approve(contract, ∞)` 一次（推荐 max approval），之后所有 `deposit` / `challenge` 都不再二次签名。

---

## 七、关键设计决策

### 7.1 为什么 1 地址 1 Pet
- 灵魂 = 身份，身份唯一
- 防作弊（多 Pet 影响战绩榜）
- 实现简单

### 7.2 为什么 v0.5 砍 referrer / Pet 加权
- **MVP 优先**：让评委一眼看懂"A 有钱 / B 挑战 / 链上随机 / 自动结算"
- **代码量减半**：280 行 → 180 行，审计盲区少 40%
- **不可逆决定**：referrer / 加权可以 v0.6 加，但不能在 MVP 阶段就堆复杂度
- **公平感**：纯 50/50 让新手敢冲，对早期增长更有利

### 7.3 为什么完全去 oracle / keeper
- **链上即真理**：seed 完全用区块数据 + 状态，任何人可重放
- **无信任**：合约自己出结果，没有"团队作弊"可能
- **零外部依赖**：不需要 Chainlink / The Graph / 任何中间件
- **即时性**：一笔 tx 完成 challenge + 结算，UX 一流

### 7.4 Gas 估算（XLayer 主网）

| 函数 | 预估 gas | 说明 |
|------|---------|------|
| summon | ~150k | ERC-721 mint + 5 SSTORE |
| deposit | ~60k | transferFrom + 1 SSTORE |
| withdraw | ~50k | transfer + 1 SSTORE |
| **challenge** | **~140k** | transferFrom + 2 transfer + 5 SSTORE + emit |
| 总 deploy | ~2.2M | 一次性，比 v0.4 砍 30% |

XLayer 上 0 gas（OnChainOS 平台覆盖）→ 用户 0 成本

---

## 八、与 OnChainOS CLI 的接口契约

Plugin 端调用 OnChainOS CLI 后，要传给合约的数据格式：

```text
profileHash = keccak256(JSON.stringify({
  portfolio: { tokens, totalValueUSD, chainAge_days },
  market:    { wins, losses, winRate, PnL_30d },
  signal:    { isSmartMoney, rank, followers },
  answers:   ["slow", "defi", "builder", "accumulator", "private"],
  computedTypeIdx: 0,
  version: "v0.1"
}))
```

完整 JSON 存到 IPFS（或链下数据库），合约只存 hash。
Dashboard 通过 `profileHash` 反向查 IPFS 即可获取完整画像。

---

## 九、待你拍板的设计决策（v0.5 MVP）

| # | 问题 | 我推荐 |
|---|------|------|
| 1 | **首发 stakeToken** | **USDT**（流通最广，OKX Wallet 默认） |
| 2 | **Pet 是否 soulbound** | **是**（强化身份语义） |
| 3 | **minStakePerBattle** | **1 USDT** |
| 4 | **maxStakePerBattle** | **10 USDT**（演示节奏好，防巨鲸） |
| 5 | **vaultCap** | **1000 USDT**（单地址上限） |
| 6 | **协议费率** | **5%**（行业标准） |
| 7 | **是否要求 B 已召唤 Pet** | **是**（PvP 即"灵魂相对"，强化身份） |

---

## 十、不做（v0.5 MVP 明确排除）

- ❌ Referrer / 推荐人分润（Phase 2.1）
- ❌ Pet 加权胜率（Phase 2.2）
- ❌ Open Challenge Pool 多人池（Phase 2.3）
- ❌ 多 token（Phase 2.4）
- ❌ Sponsored / EIP-712 代付（XLayer 本身免 gas）
- ❌ Oracle / Keeper / 定时器
- ❌ NFT 可转赠（soulbound）
- ❌ ERC-2981 royalty
- ❌ 跨链
- ❌ 治理 token

---

## 下一步（v0.5 MVP）

待 Review 通过后：
1. ✍️ 写 `CipherPetCore.sol` 实现（**约 180 行**，砍掉一切 referrer / pool / oracle / EIP-712，极简）
2. ✍️ 写 Foundry 部署脚本（XLayer testnet → mainnet）
3. 🔧 加新 Skill `cipherpet-challenge`（在 Claude Code 内发起 PvP）
4. 🌐 Dashboard 加 `/vault` 页面（deposit / withdraw / 看可挑战目标）+ `/battles` 历史页
5. 📜 写 Phase 2 路线图：解锁 referrer、Pet 加权、池子玩法、token 切换

---

## Phase 2 / 3 路线（明确放到后面，不在 MVP 范围）

| Phase | 加什么 | 理由 |
|-------|------|------|
| **2.1** | 推荐人 5% 长尾分成 | 病毒增长机制 |
| **2.2** | Pet level + reputation 加权胜率（±15% 内） | 让长期玩家有积累 |
| **2.3** | Open Challenge Pool（多人池子） | 给 KOL 拉群机会 |
| **2.4** | 多 token 支持（USDC + USDT 双轨） | 国际化 |
| **3.1** | 跨链桥（XLayer ↔ ETH ↔ Solana） | 流量入口 |
| **3.2** | DAO 治理（费率 / Phase 2 type 解锁） | 去中心化 |

---

## 附录 A：完整 PvP 流程示例（v0.5 MVP）

**场景**：A vault 已存 10 USDT；B 决定挑战 A，押 5 USDT。

```
前置:
  A: approve(USDT, contract, 10) → deposit(10)
     → vaults[A].balance = 10 USDT
  B: approve(USDT, contract, 5)

T+0   B 调 challenge(A, 5e6)
       ↓ 合约一笔 tx 内完成全部：

  1. transferFrom(B, contract, 5)         → B 钱包 -5 USDT
  2. vaults[A].balance -= 5                → A.vault: 10 → 5 USDT
  3. 奖池 = 10 USDT

  4. seed = keccak256(B, A, 5e6, blockhash, timestamp, prevrandao, nextBattleId)
     winner = (seed & 1) == 0 ? A : B

  5. 假设 seed & 1 == 1 → winner = B
     protocolFee   = 10 × 5% = 0.5 USDT
     winnerPayout  = 10 - 0.5 = 9.5 USDT

  6. transfer(B, 9.5)                      → B 拿到 9.5（净 +4.5）
     transfer(feeCollector, 0.5)            → 协议 +0.5

  7. vaults[B].wins++, vaults[A].losses++

  8. battleLog[id] = { B, A, 5e6, winner: B, ... }
     userBattles[B/A].push(id)
     nextBattleId++

  9. emit BattleResolved(id, B, A, 5e6, B, 0.5e6)

最终:
  B 钱包      : -5 + 9.5 = 净 +4.5 USDT
  A.vault    : 10 → 5 USDT (-5)
  feeCollector: +0.5
  vaults[B].wins  : +1
  vaults[A].losses: +1
```

→ **完全自治** · **即时结算** · **链上可重放验证**

---

## 附录 B：边角案例

| 场景 | 合约行为 |
|------|--------|
| A 未召唤 Pet | revert |
| B 挑战自己 | revert（B != defender） |
| amount > vaults[A].balance | revert |
| amount > maxStakePerBattle | revert |
| amount < minStakePerBattle | revert |
| B approve 不足 | revert（IERC20 标准） |
| A 想"拒绝"被挑战 | A 主动 `withdraw()` 清空 vault；后续挑战 amount > 0 自动 revert |
| 巨鲸囤积 | `vaultCap = 1000 USDT` 上限拦截 deposit |
| 同一 block 内同 B 挑战同 A 多次 | 每次结果不同（nextBattleId 单调递增进入 seed） |
