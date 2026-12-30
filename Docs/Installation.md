# Installation / 安装

Choose the arm64 ZIP or DMG and SHA256SUMS.txt from the same private release. Compare the digest of the file you downloaded with the matching line in the checksum file. With both packages present, use `shasum -a 256 -c SHA256SUMS.txt`.

Quit any previous copy. Expand the ZIP or mount the disk image. Copy MeterPaw.app to Applications and launch it from there. Use the menu bar to open Settings. Check login items again if you move the app. To roll back, quit and restore the previous copy.

These builds are ad-hoc signed. They do not carry a Developer ID or Apple notarization. macOS may decline to open a downloaded build. You can inspect the source and run `./build.sh` locally. Keep system protections enabled.

从同一私有版本下载安装包和校验文件，用 `shasum -a 256 文件名` 核对相应的校验值。退出旧版，解压 ZIP 或挂载 DMG，将应用复制到「应用程序」后启动。若移动位置请检查登录项。回退时退出并恢复备份。

分发包是本地签名，未用 Developer ID 签名或经 Apple 公证。系统可能阻止直接启动，可检查源码后自行构建，无需关闭安全保护。

## Upgrading from ThermoBar / 从旧版升级

MeterPaw 3.0.1 and later keep your preferences and uses the [existing local history](../PRIVACY.md). Quit ThermoBar before opening MeterPaw. Keep only one copy enabled at login. If you cloned the original repository over HTTPS, update its remote with the command below.

3.0.1 起应用更名为 MeterPaw，沿用原设置与[本机历史](../PRIVACY.md)。启动新版前请退出 ThermoBar。若已开启登录时启动，检查系统登录项，避免两个版本同时运行。原先通过 HTTPS 克隆的仓库可执行以下命令更新远端地址。

```sh
git remote set-url origin https://github.com/Niliyoah/MeterPaw.git
```
