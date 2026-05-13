# 贡献指南 · Contributing

感谢你愿意为 `CipherPetCore` 贡献代码！

## 本地开发

```bash
git clone https://github.com/<your-org>/cipherpet-contract.git
cd cipherpet-contract
forge install         # 拉取 forge-std + openzeppelin
forge build
forge test -vv        # 全套测试通过才能 PR
```

## 提交规范

- 改动**必须**包含相应的测试用例
- `forge test` 全绿（含 fuzz invariant）
- commit message 格式：
  - `feat: ...` 新功能
  - `fix: ...` bug 修复
  - `refactor: ...` 重构
  - `docs: ...` 文档
  - `test: ...` 仅测试

## PR Checklist

- [ ] `forge fmt` 格式化
- [ ] `forge test -vv` 全绿
- [ ] 改动了 storage layout？请在 PR 描述中显式标注 ⚠️
- [ ] 改动了 invariant 测试期望？请说明为什么旧 invariant 不再适用
- [ ] 改动会影响已部署合约 ABI？前端 / Plugin / Worker 仓库需同步 PR

## 安全相关

如果你的 PR 与安全修复相关，**请先看 [SECURITY.md](./SECURITY.md)**，必要时通过私下渠道联系，不要在 PR 公开披露漏洞细节。

## 行为准则

友善、专业、聚焦技术。
