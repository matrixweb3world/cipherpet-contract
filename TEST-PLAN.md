# CipherPetCore v3 · 测试 Spec

> **状态：执行中** · 与 `SECURITY.md` 同级 · v3 上 mainnet 的硬性前置条件

## 1. v3 改动清单（圈定本次审计的"新代码面"）

| # | 改动 | 影响 | 位置 |
|---|---|---|---|
| Δ1 | 新增 storage `uint128 totalVaultLocked` | 全局 O(1) 资金池计数 | `L68` |
| Δ2 | `deposit` 同步 `totalVaultLocked +=` | 增量记账 | `L139` |
| Δ3 | `withdraw` 同步 `totalVaultLocked -=` | 增量记账 | `L157` |
| Δ4 | `challenge` 改为**对称 vault 模式** | 资金流根本性变化 | `L175–250` |
| Δ5 | challenge 内**零外部 token 调用** | 重入面 → 0 | `L197–249` |
| Δ6 | challenge 加 payout 上限 `amount > uint128.max / 2` | 防 `amount*2` 溢出 | `L187–189` |
| Δ7 | challenge 余额扣减用 `unchecked` 块 | 依赖前置 Check | `L202–206` |
| Δ8 | challenge 双向 Check：双方 vault 都必须 ≥ amount | 游戏机制变化 | `L192–195` |
| Δ9 | 派奖 `2*amount` 直入 winner.vault（不再 transfer 给钱包） | 资金生命周期变化 | `L225–229` |
| Δ10 | 每场 battle 发 3 条 `VaultBalanceChanged` | 索引/审计可重放 | `L212/213/229` |
| Δ11 | 新增 view `getPoolStatus()` | 健康度自检 | `L417–426` |
| Δ12 | 接口新增 `totalVaultLocked()` getter | ABI 变化 | `ICipherPetCore` |

---

## 2. 不变量 spec（INV-1 ~ INV-12）

**主不变量（强等式）**

```
INV-1   Σ _vaults[u].balance  ==  totalVaultLocked              (ABS恒等)
INV-2   stakeToken.balanceOf(this)  ≥  totalVaultLocked         (偿付能力)
INV-3   surplus := heldUSDT − totalVaultLocked  ≥  0
```

**派生不变量**

```
INV-4   ∀ deposit(amt):   Δtotal == +amt && ΔbalanceOf(core) == +amt
INV-5   ∀ withdraw(amt):  Δtotal == -amt && ΔbalanceOf(core) == -amt
INV-6   ∀ challenge(d,amt):
        Δtotal == 0
        ΔbalanceOf(core) == 0
        Δ(cV.balance + dV.balance) == 0    (内部资金守恒)
        ΔtotalVolume == +2*amt
INV-7   ∀ summon():       Δtotal == 0 && ΔbalanceOf(core) == 0
```

**计数 / 一致性**

```
INV-8   totalSummoned == _allSummoned.length == Σ _petTypeCount[i]
INV-9   nextBattleId == totalBattles
INV-10  totalVolume == Σ_battles 2*amount_i
INV-11  ∀ a: !_summoned[a]  →  _vaults[a].balance == 0
INV-12  Soulbound：tokenId 的 ownerOf 永远等于 mint 时 owner
```

---

## 3. 单元测试矩阵

### T-LOCK-* · 资金池记账（Δ1/Δ2/Δ3）
| ID | 验证 |
|---|---|
| `T-LOCK-01` | deposit 后 `totalVaultLocked == amount` |
| `T-LOCK-02` | withdraw 后 `totalVaultLocked -= amount` |
| `T-LOCK-03` | 多用户 deposit 后 `totalVaultLocked == Σ vault.balance` |
| `T-LOCK-04` | withdraw 到 0 后 `totalVaultLocked` 不会下溢 |
| `T-LOCK-05` | deposit(0) revert，`totalVaultLocked` 不变 |
| `T-LOCK-06` | withdraw 余额不足 revert，`totalVaultLocked` 不变 |

### T-CHL-* · 对称 vault challenge（Δ4/Δ5/Δ8/Δ9）
| ID | 验证 |
|---|---|
| `T-CHL-01` | challenger vault < amount 时 revert |
| `T-CHL-02` | defender vault < amount 时 revert |
| `T-CHL-03` | 双方 vault == amount 时成功，loser=0、winner=2*amount |
| `T-CHL-04` | challenge 前后 `USDT.balanceOf(core)` 不变 |
| `T-CHL-05` | challenge 前后 challenger/defender 钱包 USDT 不变 |
| `T-CHL-06` | challenge 前后两侧 vault 之和守恒 |
| `T-CHL-07` | challenge 前后 `totalVaultLocked` 不变 |
| `T-CHL-08` | 强制 defender 赢：defender.vault = pre - amount + 2*amount |
| `T-CHL-09` | 强制 challenger 赢：challenger.vault = pre - amount + 2*amount |
| `T-CHL-10` | 战绩 + counters 正确（battleId++/wins++/losses++/volume+=2*amt） |
| `T-CHL-11` | 自挑战 revert（即便双方 vault 充足） |

### T-CAP-* · payout 溢出阈值（Δ6）
| ID | 验证 |
|---|---|
| `T-CAP-01` | `amount == uint128.max / 2` 成功 |
| `T-CAP-02` | `amount == uint128.max / 2 + 1` revert |
| `T-CAP-03` | `amount == uint128.max` revert |
| `T-CAP-04` | cap 边界下 payout = 2*amount 不溢出，winner 收到精确值 |

> **T-CAP-05（winner 余额溢出）**：经 INV-1 保证后不可达，由 invariant 套件覆盖。

### T-UNCHK-* · unchecked 块正确性（Δ7）
| ID | 验证 |
|---|---|
| `T-UNCHK-01` | 双方余额恰好 = amount，扣完归零无 panic |
| `T-UNCHK-02` | 余额 = amount + 1，扣完剩 1 |
| `T-UNCHK-03` | 恶意 onERC721Received 在 summon 回调中操作合约：state 一致、不破不变量 |

### T-EVT-* · 三事件审计可重放（Δ10）
| ID | 验证 |
|---|---|
| `T-EVT-01` | 1 challenge 发出恰好 3 条 `VaultBalanceChanged` |
| `T-EVT-02` | 顺序：challenger(-) → defender(-) → winner(+) |
| `T-EVT-03` | 三条 delta 之和 = 0 |
| `T-EVT-04` | 每条 newBalance 与 storage 实时余额一致 |
| `T-EVT-05` | `BattleResolved` 在 3 条之后 |
| `T-EVT-06` | deposit / withdraw 也发 `VaultBalanceChanged` 正确 |

### T-POOL-* · `getPoolStatus`（Δ11）
| ID | 验证 |
|---|---|
| `T-POOL-01` | 部署后 (0, 0, 0) |
| `T-POOL-02` | deposit 后 (locked, locked, 0) |
| `T-POOL-03` | 直接给合约转 USDT 后 `surplus == 转入量` |
| `T-POOL-04` | surplus 不可被任何 public 路径提走 |
| `T-POOL-05` | challenge 前后 `lockedUSDT` 不变 |
| `T-POOL-06` | 任意操作序列后 `heldUSDT ≥ lockedUSDT` |

---

## 4. Fuzz 测试（≥ 4096 runs）

| ID | 性质 |
|---|---|
| `F-DEP` | deposit: `Δtotal == +amt` |
| `F-WD` | withdraw: `Δtotal == -amt` |
| `F-CHL` | challenge: `Δtotal == 0` |
| `F-CHL-BAL` | challenge: `Δ(USDT.balanceOf(core)) == 0` |
| `F-CAP-IN` | amount ∈ [MIN, uint128.max/2] 永不 revert |
| `F-CAP-OUT` | amount > uint128.max/2 100% revert |
| `F-WIN` | winner ∈ {challenger, defender}，永不为 0 |

---

## 5. Invariant 测试

**Handler**：对称 vault check，5 个 actor，含 `donateUSDT` 模拟外部转账。

**Profiles**

```toml
[profile.default.invariant]   # 默认档：松、含 surplus 注入
runs = 256
depth = 50
fail_on_revert = false

[profile.ci.invariant]        # CI：扩大随机覆盖
runs = 1024
depth = 100
fail_on_revert = false

[profile.strict.invariant]    # 严格档：handler 必无 revert，验证合法路径下系统不破
runs = 4096
depth = 200
fail_on_revert = true
```

**断言**：INV-1 ~ INV-12 全部以 Foundry invariant 函数实现。

---

## 6. v2 失效用例清单（必须在跑测前清理）

下列 v2 单测依赖"challenger 用钱包 USDT"假设，在 v3 全部失效，已加 `vm.skip(true)` 标记，并迁移到 `test/unit/Challenge.t.sol`：

- `test_Challenge_DefenderWins_Scenario` → 迁移到 `test_Challenge_DefenderWins`
- `test_Challenge_ChallengerWins_Scenario` → 迁移到 `test_Challenge_ChallengerWins`
- `test_Challenge_AcceptsLargeAmount_NoCap` → 拆为 `T-CAP-01..04`
- `testFuzz_Challenge_BattleLogged` → `test/fuzz/Derived.t.sol`
- `test_FairnessOverTrials` → `test_Challenge_FairnessOverTrials`
- `test_GetUserBattles_Pagination` → `test_GetUserBattles_Pagination_v3`
- `test_ProtocolStats` → `test_ProtocolStats_v3`

---

## 7. 验收门槛（"可发主网"硬条件）

| 门槛 | 条件 |
|---|---|
| G1 | 第 6 节失效单测全部修复或迁移 |
| G2 | 第 3 节 v3 新单测全部绿 |
| G3 | 第 4 节 fuzz（每条 ≥ 4096 runs）全绿 |
| G4 | strict 档 invariant（4096×200, `fail_on_revert=true`）下 0 revert |
| G5 | 审计方书面确认 P0-A~E（资金池簿记、溢出阈值、unchecked、cast、链上随机）无 finding |
| G6 | `forge coverage` 行覆盖 ≥ 98%、分支覆盖 ≥ 95% |
| G7 | mainnet fork 10 轮全流程 e2e 通过 |

---

## 8. 文件组织

```
test/
├── helpers/
│   └── TestBase.sol             # 共享 setup + _grindWinner
├── unit/
│   ├── Vault.t.sol              # T-LOCK-*
│   ├── Challenge.t.sol          # T-CHL-* + T-CAP-* + T-UNCHK-*
│   ├── Events.t.sol             # T-EVT-*
│   └── PoolStatus.t.sol         # T-POOL-*
├── fuzz/
│   └── Derived.t.sol            # F-*
├── invariant/
│   └── StrictInvariant.t.sol    # INV-1 ~ INV-12（strict 档）
├── MockUSDT.sol                 # 既有
├── CipherPetCore.t.sol          # 既有 v2 (7 条 vm.skip)
└── Invariant.t.sol              # 既有 v2 (handler 已修对称)
```
