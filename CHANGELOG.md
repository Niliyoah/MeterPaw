# Changelog

## 3.1.0 · 2026-12-31

MeterPaw 3.1.0 · Private release candidate for open-source distribution

- Quota reading stays off by default. Only explicit settings restore online sync. Clearing history returns the next activation to local mode.
- Missing temperature readings and experimental sensor mappings have separate states. Diagnostics use an explicit field list.
- A clean rehearsal checks both packages and their contents. The two menu layouts, installation, removal and supported devices are documented in English and Chinese.

本版沿用原设置与数据库。旧配置缺少授权字段时不会自动联网，清空历史后重开默认仅本机。增加缺测提示、诊断字段校验和独立发布演练。

**本地签名测试包**，系统可能阻止打开。推荐从源码构建。仅基础款 M2 Mac mini 经过实机测试。

[Installation / 安装](Docs/Installation.md) · [Hardware / 硬件](Docs/Compatibility.md) · [FAQ](Docs/FAQ.md)

## 3.0.9 · 2026-12-31

Rehearse clean builds and cover local-only reactivation after history reset. 增加从 HEAD 独立重建和重开额度验证。

## 3.0.8 · 2026-12-31

Verify app metadata and packaged content before and after ZIP extraction. 增加安装、升级、卸载说明及独立的正式分发检查。

## 3.0.7 · 2026-12-31

Refresh the bilingual home pages with menu previews, a roadmap and FAQ. 更新品牌横幅、单行和双行预览及设备说明。

## 3.0.6 · 2026-12-31

Add a security reporting route, review criteria and release checklist. 补充敏感问题分流、贡献要求和发布权限清单。

## 3.0.5 · 2026-12-31

Pin GitHub Actions and separate read-only verification from draft creation. 默认只读演练，校验版本、标签、变更说明和两个安装包的 SHA-256。

## 3.0.4 · 2026-12-31

Distinguish missing temperatures from unverified mappings. 增加诊断版本字段和导出白名单测试，不改变硬件支持承诺。

## 3.0.3 · 2026-12-31

Require saved quota access and a valid interval for account sync. 旧设置缺失、清空或重开时不自动联网，补充账户混用提示。

## 3.0.2 · 2026-12-30

The four toes of the new paw icon double as gauge marks. An amber needle points to the highlighted toe. When all readings are hidden, the menu bar shows a monochrome version with a needle cutout. Your metrics, preferences and history are unchanged.

新版图标用四个趾垫表示刻度，橙色指针指向高亮趾垫。隐藏所有指标时，菜单栏显示带镂空指针的单色爪印。原有指标、设置和历史记录保持不变。

Ad-hoc signed arm64 build without Apple notarization. [Installation / 安装说明](Docs/Installation.md)

## 3.0.1 · 2026-12-30

ThermoBar is now **MeterPaw**. The new icon pairs a wolf track with a gauge. The same paw appears when all menu bar readings are hidden.

- Quit ThermoBar before starting MeterPaw. Preferences and existing local history are preserved. Check login items if you previously enabled launch at login.
- Updated the bilingual guides, screenshots, repository links and private release workflow. The arm64 packages are ad-hoc signed and have no Apple notarization.

本版正式更名为 **MeterPaw**，采用狼爪仪表盘图标。请先退出旧版再启动新版。设置和历史沿用原数据，已开启登录时启动的用户请检查登录项。

[Installation / 安装说明](Docs/Installation.md) · [Compatibility / 兼容性](Docs/Compatibility.md)

## 3.0.0 · 2026-12-30

First private distribution under the MIT license. This arm64 build is ad-hoc signed and has not been notarized by Apple. [Installation](Docs/Installation.md) · [Compatibility](Docs/Compatibility.md)

- **2.9.0** · Codex is off on fresh installs. Enable local quota events or optional account sync. Added history clearing, independent icon artwork, privacy policy and notices.
- **2.9.1** · Separated device detection, application logic, sensors and graphical tests. Unmapped devices retain basic resource data.
- **2.9.2** · Added experimental M1–M5 temperature profiles and a user-initiated JSON availability report. Only the base M2 Mac mini has been tested on hardware.
- **2.9.3** · Added English, Simplified Chinese, system language selection, Celsius/Fahrenheit and currency choices. Stored temperature limits remain in Celsius.
- **2.9.4** · Updated icons, layouts, bilingual documentation and previews.
- **2.9.5** · Added CI, issue templates, installation packages, checksums and a separate private release workflow.
- **3.0.0-beta** · Tested the migration, bilingual controls, missing-CLI path, history reset and clean builds. CLI initialization now reports the app version.

Existing installations retain saved choices. No user action is needed for migration. Historical measurements are local. Energy estimates exclude missing periods. A zero fan reading is inconclusive, and a media power state cannot indicate utilization.

### 中文摘要

3.0 首次提供 MIT 授权的私有分发包。新增中英文、温度单位、币种、M1 至 M5 的候选温度映射与脱敏诊断。新装默认关闭 Codex，升级保留已有设置。可在「设置 → 扩展」清除应用历史。仅基础款 M2 Mac mini 已实机验证。安装包为本地签名，未经 Apple 公证。

## 2.8

Initial repository snapshot. Hardware monitoring, energy estimates, seven-day history, per-sensor alerts and optional Codex displays. See [the implementation plan](PLANS.md) for earlier milestones.
