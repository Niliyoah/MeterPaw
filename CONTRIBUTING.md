# Contributing / 参与贡献

Start from main and keep changes focused. Include reproduction steps, the relevant macOS and chip family, and tests. Run `./test.sh` and `./build.sh` on an Apple Silicon Mac. The graphical integration suite is optional and requires the verified M2 device. Never include personal logs, screenshots with account information, or signing credentials.

For new hardware profiles provide a reviewed, minimal sensor export and describe what was measured. Keep unverified mappings separate from verified devices. Preserve saved identifiers, update both languages, and document breaking changes.

请从 main 创建分支，提交小范围修改、复现步骤和测试结果。增加硬件映射时请说明验证范围，诊断文件需自行检查后再分享。请保持偏好项向后兼容并同步更新中英文。提交代码适用本仓库 MIT 许可证。

## Review checklist / 审查清单

- Test a fresh build from a clean checkout. When changing the settings schema, cover missing fields, explicit opt-out, upgrades and restart. Explain any network access.
- Use synthetic quota fixtures. Keep the UI suite on the verified Mac and review captures before attaching them. Send sensitive reports through [SECURITY.md](SECURITY.md).
- Pin Actions to reviewed full commit hashes. Changes to workflows, release scripts, local data access and licences need focused review. Do not change version tags in a contribution.
- By submitting code you agree to distribute your contribution under this repository’s MIT license. Identify sources of reused material and preserve required notices.

涉及网络、迁移或发布权限时，请在 PR 说明行为变化和验证方法。请勿为测试提供个人凭据或上传构建产物。外部材料注明出处、版本及许可。
