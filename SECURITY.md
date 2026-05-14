# 安全策略 · Security Policy

## 上报漏洞

如果你发现 `CipherPetCore` 合约（已部署在 X Layer mainnet `0xF09877E72E1b133524DE3491DD1BBF89CcF9BF0e`，v3 生产版本）的安全漏洞，**请不要直接开 GitHub Issue 公开披露**——这可能导致用户资金被攻击者抢先利用。

请通过以下渠道私下联系项目方：
- 邮件：`security@0xsoul.fun`（占位 · 替换为你的真实邮箱）
- 或在 GitHub 上打开一个 Private Vulnerability Report（如果该仓库已开启）

我们承诺：
- 24 小时内确认收到
- 7 天内给出初步修复或风险说明
- 修复发布后会在 release notes 与 hall of fame 致谢上报者

## 在审计范围内的资产

- `src/CipherPetCore.sol`
- `src/ICipherPetCore.sol`
- `script/DeployMainnetV3.s.sol`

## 在审计范围外（建议不要花时间）

- `test/`、`script/Deploy.s.sol`、`script/SmokeTest.s.sol`（不上生产）
- `lib/`（OpenZeppelin / forge-std，已通过原厂审计）

## 已知设计取舍（非漏洞）

- **链上随机不抗矿工/sequencer 操纵**：合约用 `keccak256(blockhash + prevrandao + tx.origin + ...)` 做 50/50 随机。X Layer 是 OP-Stack rollup，sequencer 理论上可观察 mempool 提前模拟结果。50/50 PvP 场景操纵收益有限（最多让自己赢一次，仍需付押金），已接受。
- **无 admin / 不可升级**：合约部署后 0 admin function，**任何 bug 无法热修**。这是 trust-minimization 设计，不是缺陷。
- **Soulbound 永久不可转**：mint 后 Pet 永远绑定 owner，没有 burn 函数。这是 feature，不是缺陷。

## 测试覆盖

详见 [AUDIT-READINESS.md](./AUDIT-READINESS.md) · 测试方案 [TEST-PLAN.md](./TEST-PLAN.md)

```
forge test                                  # 11 套件 · 111 tests · ALL PASS
FOUNDRY_PROFILE=strict forge test \
  --match-path "test/invariant/*"           # 819,200 调用 · 0 reverts
forge test --match-path "test/fork/*"       # XLayer mainnet 真实 USD₮0 e2e
forge coverage                              # Lines/Statements/Branches/Funcs 100%
```

核心不变量（v3）：
- **INV-1**: `totalVaultLocked == Σ _vaults[u].balance`（强等式）
- **INV-2**: `USDT.balanceOf(core) ≥ totalVaultLocked`（偿付能力）
- **INV-6**: challenge 前后 `Δ(totalVaultLocked) == 0`（资金池净零）

819,200 次随机 fuzz 调用（strict 档 `fail_on_revert=true`）0 reverts → 资金池簿记、对称 vault 守恒在所有可达状态下都 hold。
