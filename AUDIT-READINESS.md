# CipherPetCore v3 · 审计就绪交付包

> **状态：READY FOR AUDIT** · 2026-05-14
> 主合约：`0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e` (XLayer mainnet · chainId 196 · v3)
> 押注代币：USD₮0 `0x779Ded0c9e1022225f8E0630b35a9b54bE713736`

---

## 1. 一句话概要

v3 把外部 token 调用从 `challenge()` 完全抽走，改为**对称 vault 内部簿记 + O(1) 锁仓计数器**。审计需验证两条强等式：

```
INV-1   Σ _vaults[u].balance  ==  totalVaultLocked            （ABS 恒等）
INV-2   stakeToken.balanceOf(this)  ≥  totalVaultLocked        （偿付能力）
```

---

## 2. 审计范围

| 文件 | LOC | 说明 |
|---|---|---|
| `src/CipherPetCore.sol` | ~418 | 主合约 |
| `src/ICipherPetCore.sol` | ~150 | 接口 + structs + errors + events |
| `script/DeployMainnetV2.s.sol` | ~50 | 构造参数 + chainId 校验 |

**Out-of-scope**：`test/`、通用 deploy/smoketest 脚本、`lib/`（OpenZeppelin v5.6.1、forge-std v1.16.1）。

---

## 3. 测试结果（统一报告）

### 3.1 默认档（`forge test`）

```
11 test suites · 111 tests · ALL PASS · 0 failed · 0 skipped
执行时间：~4s
```

| 套件 | 通过 | 角色 |
|---|---|---|
| `CipherPetCoreTest` | 36/36 | v2 legacy（已迁移 v3 对称语义） |
| `ChallengeTest` | 20/20 | T-CHL / T-CAP / T-UNCHK 对称 vault + cap + unchecked |
| `VaultTest` | 8/8 | T-LOCK-* 资金池簿记 |
| `EventsTest` | 6/6 | T-EVT-* 3 条 VaultBalanceChanged 顺序与零和 |
| `PoolStatusTest` | 6/6 | T-POOL-* `getPoolStatus` 健康度 |
| `ViewsTest` | 9/9 | view 函数 + 分页边界 |
| `EdgeBranchTest` | 2/2 | 构造 0 地址 / withdraw(0) revert |
| `DerivedFuzzTest` | 7/7 | F-* 派生不变量 fuzz |
| `InvariantTest` | 4/4 | v2 invariant（含 INV-1） |
| `StrictInvariantTest` | 8/8 | INV-1 ~ INV-12 默认 256×50 档 |
| `MainnetForkTest` | 5/5 | G7 真实 USD₮0 e2e |

### 3.2 严格档（`FOUNDRY_PROFILE=strict`）

```
StrictInvariantTest · 8 invariants × 4096 runs × 200 depth
≈ 819,200 链路调用 · StrictHandler reverts：0
fail_on_revert=true（任意 handler revert 即失败）
执行时间：~120s
```

| 不变量 | 含义 | 状态 |
|---|---|---|
| **INV-1** | `totalVaultLocked == Σ vault.balance`（强等式） | ✅ 819,200 调用 0 偏差 |
| **INV-2** | `heldUSDT ≥ totalVaultLocked`（偿付能力） | ✅ |
| **INV-3** | `surplus ≥ 0` | ✅ |
| **INV-8** | `totalSummoned == 5` 稳定 | ✅ |
| **INV-9** | `nextBattleId == totalBattles` | ✅ |
| **INV-10** | `totalVolume == Σ 2*amount`（handler 期望） | ✅ |
| **INV-11** | 未召唤地址 vault 必为 0 | ✅ |
| **INV-12** | Soulbound owner 永不变 | ✅ |

### 3.3 Mainnet Fork e2e（G7 · 真实 USD₮0）

```
test/fork/MainnetFork.t.sol · 5/5 PASS
依赖 XLAYER_RPC_URL 环境变量；缺失自动 vm.skip
```

| ID | 验证 |
|---|---|
| FORK-01 | deposit / withdraw 在真实 USD₮0 上**无 fee-on-transfer / rebase** |
| FORK-02 | challenge 前后合约 USDT balance **严格守恒**（0 外部调用） |
| FORK-03 | 10 场连续 challenge 后 INV-1 / INV-2 仍 hold |
| FORK-04 | 全清算后合约 USDT = 0（无残留） |
| FORK-05 | `getPoolStatus` 在真实 token 上语义正确 |

### 3.4 覆盖率（`forge coverage`）

```
src/CipherPetCore.sol
  Lines:      100.00% (156/156)
  Statements: 100.00% (185/185)
  Branches:   100.00% (25/25)
  Funcs:      100.00% (23/23)
```

---

## 4. 已验证的安全议题

| # | 议题 | 验证方式 | 结论 |
|---|---|---|---|
| **P0-A** | 资金池簿记完整性 | INV-1 strict 819,200 调用 | ✅ 无偏差 |
| **P0-B** | `totalVaultLocked` 自身溢出 | strict handler 边界 check | ✅ 不可达（uint128 ≫ USDT 总量） |
| **P0-C** | `unchecked` 块正确性 | T-UNCHK-01/02 + INV-1 联合 | ✅ 依赖前置 Check 严格 |
| **P0-D** | payout cap 边界（`amount > uint128.max/2`） | T-CAP-01..04 + F-CAP-OUT × 1024 | ✅ 严格守住 |
| **P0-E** | `int128(amount)` cast 安全 | cap 保证 `amount < 2^127` → cast 永 ≥ 0 | ✅ 数学保证 |
| **P1-A** | 对称 vault challenge 资金守恒 | T-CHL-04/05/06/07 + F-CHL × 1024 + FORK-02/03 | ✅ |
| **P1-B** | 0 外部调用 / 重入面 | T-CHL-04 + FORK-02（链上 USDT balance 不变） | ✅ |
| **P1-C** | Soulbound 不可逃逸 | v2 legacy 4 条 + INV-12 fuzz | ✅ |
| **P1-D** | 3 条 VaultBalanceChanged 顺序 / 零和 | T-EVT-01..05 | ✅ |
| **P1-E** | USD₮0 兼容性（fee / rebase） | FORK-01（真实 token） | ✅ 无 fee-on-transfer |

---

## 5. 已声明的设计取舍（非漏洞）

| 取舍 | 理由 |
|---|---|
| 链上 50/50 随机不抗 sequencer 操纵 | 操纵收益有限，团队接受；详见 `SECURITY.md` |
| 无 admin / 不可升级 | trust-minimization 优先；任何 Medium+ 漏洞 = 必须重新部署 |
| Soulbound 永久不可转 / 不可 burn | 协议核心 feature |
| 无 stake / vault 上限 | 靠 uint128 + ERC-20 总量自然约束；v3 加 payout cap |
| `surplus` 不可提走 | 任何外部 transfer 进合约的 USDT 永久锁定，是 feature |

---

## 6. 审计方建议交付物

1. **不变量证明 / 扩展 invariant**
   - INV-1 形式化论证（Halmos / Certora rule 优先）或更高 runs/depth 的 fuzz 验证
   - 是否需要补充更强的派生不变量（如 winner.balance 永不超过 `totalVaultLocked`）

2. **链上随机经济攻击 PoC**
   - 在 XLayer gas 价格下，challenger 通过 `eth_call` grinding 把胜率从 50% 拉到 X% 的实际成本
   - sequencer 抢跑场景的可行性评估

3. **严重度评分口径**
   - 因不可升级，请按"Medium+ 漏洞 = 资产迁移重新部署"打分
   - 同等漏洞在可升级合约里可能 Low，在此处需上调

4. **签字结论**
   - "INV-1 / INV-2 在所有可达状态下 hold" 或反例
   - 已验证议题（第 4 节）的独立确认

---

## 7. 复现指令

```bash
# 默认档（全套，~4s）
forge test

# 严格档 invariant（~2min）
FOUNDRY_PROFILE=strict forge test --match-path "test/invariant/*"

# Mainnet fork e2e
export XLAYER_RPC_URL=https://...
forge test --match-path "test/fork/*"

# 覆盖率
forge coverage --no-match-coverage "test|script"
```

---

## 8. 文件清单（审计方对接）

```
src/
├── CipherPetCore.sol           # 主合约（in-scope）
└── ICipherPetCore.sol          # 接口（in-scope）

script/
└── DeployMainnetV2.s.sol       # 部署脚本（in-scope）

test/
├── helpers/CipherTestBase.sol  # 共享 setup + winner-grind
├── unit/                       # T-LOCK / T-CHL / T-CAP / T-UNCHK / T-EVT / T-POOL / T-VIEW
├── fuzz/Derived.t.sol          # F-* fuzz
├── invariant/StrictInvariant.t.sol  # INV-1 ~ INV-12 strict 档
├── fork/MainnetFork.t.sol      # G7 mainnet fork e2e
├── CipherPetCore.t.sol         # v2 legacy（已适配 v3）
├── Invariant.t.sol             # v2 legacy invariant（含 INV-1）
└── MockUSDT.sol                # 测试用 6-decimal mock

TEST-PLAN.md                    # 测试方案（本文档配套）
SECURITY.md                     # 安全策略 + 设计取舍声明
DESIGN.md                       # v0.7 完整设计 spec
deployment.json                 # mainnet 地址 + 构造参数 + 编译器配置
```

---

## 9. 联系方式

漏洞上报请走 [SECURITY.md](./SECURITY.md) 私下渠道，**不要**在 GitHub Issue / PR 公开披露。
