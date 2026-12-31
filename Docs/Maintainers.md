# Maintainer checklist / 维护清单

## Before publishing / 发布前

1. Check that the version keys, build number, changelog and lightweight tag agree with the reviewed main commit. Rebuild from a clean source tree. Run the offline tests and the UI suite on the verified Mac.
2. Run `./package.sh`, then `Tools/verify-release.sh "v$(plutil -extract MeterPawVersion raw Resources/Info.plist)"`. Inspect NOTES.md and compare the ZIP and mounted DMG contents. A successful checksum check alone does not identify the publisher.
3. Run **Release rehearsal and draft** from main with the existing tag. Leave **draft** unchecked for read-only verification. A checked run transfers artifacts from the verification job and creates only a draft. Review its three assets, checksum file and bilingual notes before publishing manually. Do not replace a published binary under the same tag.
4. The write job is restricted to this repository. Public drafts additionally require the repository variable `METERPAW_PUBLIC_DRAFTS` set to `enabled`. Leave it unset until a separate decision. No workflow changes repository visibility.

## Repository settings / 仓库设置

- Require the **mac** check on main when available. Prevent force pushes and deletion. Restrict updates and deletion of existing v* tags. Avoid a review-count rule that locks out the only maintainer.
- Keep default workflow tokens read-only, require full SHA pins and review Dependabot updates against upstream tags. Never run untrusted PR code with release credentials or on a personal runner.
- Before changing visibility review history, artifacts, workflow logs and release notes. Check access to earlier releases. Do not assume old downloads disappear.
- At public launch verify outside-fork approval, private vulnerability reporting, secret scanning, push protection and dependency alerts. Check the reporting link while signed out. Document any unavailable setting.

公开须单独决定。若套餐限制导致分支或标签保护不可用，记录缺口，发布前手动核对 main 与标签。审查外部 PR 的工作流与脚本，未审查的代码不接触写权限或签名身份。公开前复查旧版附件、日志和历史。公开后确认安全报告入口可用，再决定是否启用公开草稿。

## Clean rehearsal / 干净源码演练

Run `Tools/rehearse.sh` from a Git clone to build the current committed HEAD without untracked files. Use `Tools/rehearse.sh --ui` only in the verified Mac’s graphical session. The separate directory under build contains packages, checksums and release notes for review. No GitHub credentials are needed.

脚本只读当前 HEAD 并在本地生成验证结果，不包含未提交改动。上传前确认产物版本、签名方式、校验值和草稿说明。请勿上传整个演练目录。
