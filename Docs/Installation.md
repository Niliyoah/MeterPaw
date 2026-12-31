# Installation / 安装

## Recommended source build / 推荐从源码构建

Use an Apple Silicon Mac with Xcode and Swift 6. Quit older copies first. In the Terminal, run the following from a directory where you keep source projects.

需要 Apple Silicon 和带 Swift 6 的 Xcode。退出旧版，在存放代码的目录运行下列命令。仓库仍为私有时需要已有的 GitHub 访问权限。

```sh
git clone https://github.com/Niliyoah/MeterPaw.git
cd MeterPaw
./test.sh
./build.sh
./Tools/check-app.sh build/MeterPaw.app
open build/MeterPaw.app
```

For a permanent install, quit the test copy, move MeterPaw.app to Applications and reopen it there before enabling launch at login. The app runs in the menu bar.

长期使用时先退出测试副本，把 MeterPaw.app 移到「应用程序」，从新位置启动后再启用登录项。应用常驻菜单栏。

## Test packages / 测试包

Choose the arm64 ZIP or DMG and SHA256SUMS.txt from the same release. Compare the digest of the file you downloaded with the matching line in the checksum file. With both packages present, use `shasum -a 256 -c SHA256SUMS.txt`.

Quit any previous copy. Expand the ZIP or mount the disk image. Copy MeterPaw.app to Applications and launch it from there. Use the menu bar to open Settings. Check login items again if you move the app. To roll back, quit and restore the previous copy.

These builds are ad-hoc signed. They do not carry a Developer ID or Apple notarization. macOS may decline to open a downloaded build. You can inspect the source and run `./build.sh` locally. Keep system protections enabled.

从同一版本下载安装包和校验文件，用 `shasum -a 256 文件名` 核对相应的校验值。退出旧版，解压 ZIP 或挂载 DMG，将应用复制到「应用程序」后启动。若移动位置请检查登录项。回退时退出并恢复备份。

分发包是本地签名，未用 Developer ID 签名或经 Apple 公证。系统可能阻止直接启动，可检查源码后自行构建，无需关闭安全保护。

## Upgrading from ThermoBar / 从旧版升级

MeterPaw 3.0.1 and later keep your preferences and uses the [existing local history](../PRIVACY.md). Quit ThermoBar before opening MeterPaw. Keep only one copy enabled at login. If you cloned the original repository over HTTPS, update its remote with the command below.

3.0.1 起应用更名为 MeterPaw，沿用原设置与[本机历史](../PRIVACY.md)。启动新版前请退出 ThermoBar。若已开启登录时启动，检查系统登录项，避免两个版本同时运行。原先通过 HTTPS 克隆的仓库可执行以下命令更新远端地址。

```sh
git remote set-url origin https://github.com/Niliyoah/MeterPaw.git
```

## Remove or reset / 卸载或重置

1. Disable launch at login in Settings → General. To clear measurements, choose Settings → Extras → Clear History and confirm. Sampling resumes while the app runs. Quit promptly.
2. Move the app to Trash. Removing the app alone preserves preferences and measurements for reinstall.
3. For a complete reset after quitting all copies, back up any data you need. Remove only the app’s history files (`history.sqlite` and any companion journal, WAL or SHM files) in `~/Library/Application Support/MeterPaw/` and, for upgrades, `~/Library/Application Support/ThermoBar/`. If both databases exist, removing only the newer one can make the old one active again. To discard preferences as well, run `defaults delete local.niliyoah.ThermoBar`. Both versions share this domain.

在「设置 → 通用」关闭登录启动。若需清理读数，在「设置 → 扩展」确认清除历史，随即退出，避免继续采样。将应用移到废纸篓。仅移除应用会保留数据，便于重装。

若需彻底重置，先退出所有新旧副本并备份。检查上方两个目录，仅移除本应用的历史库和配套日志。若只删除新库，旧库可能重新启用。上面的 defaults 命令会清空两个版本共用的偏好，包括用电、流量和文件路径。无需删除 Codex 会话或用户选取的源文件。

## Distribution checks / 分发核验

The default check verifies integrity. Before wider binary distribution, sign the app using a Developer ID Application identity and Hardened Runtime, notarize and staple it, then run `Tools/check-app.sh /path/to/MeterPaw.app --distribution`. Verify the final DMG and browser installation separately. The default build deliberately fails this stronger check. Never put signing material in this repository.

普通检查只验证完整性。正式分发另需 Developer ID、强化运行时、公证和装订。强校验应拒绝当前本地签名包。最终镜像及浏览器下载后的首次启动还需独立验证，签名材料不要放进仓库。
