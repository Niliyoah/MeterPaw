<img src="Docs/Images/MeterPaw.png" width="108" alt="MeterPaw">

# MeterPaw

一只守护 Mac 的小狼爪。

[English](README.md) · 简体中文

[安装指南](Docs/Installation.md) · [兼容性](Docs/Compatibility.md) · [隐私](PRIVACY.md) · [MIT](LICENSE)

一款面向 Apple Silicon、在 M2 Mac mini 上验证的 macOS 菜单栏监控工具。可按需组合温度、资源占用、功耗、网速和 Codex 剩余额度，支持单行与双行布局。

| 传感器 | 实时功耗 | 每日用电 |
| --- | --- | --- |
| ![传感器](Docs/Images/Board-zh.png) | ![实时功耗](Docs/Images/Power-zh.png) | ![每日用电](Docs/Images/Energy-zh.png) |

## 功能

- 查看 CPU 各核心、GPU、SSD、Wi-Fi 与电源管理芯片温度，以及风扇反馈和系统热状态。
- 按需查看内存、硬盘、网络和进程。收藏高级测点后可设置别名、菜单栏显示和超限提醒。
- 查看最近 7 天的硬件趋势和每日用电估算，按自定义电价计算费用。
- 可选接入 Codex，查看剩余额度、重置时间、阶梯曲线和按重置周期分段的每日消耗。

## 构建和运行

版本 3.0.1，采用 Swift 6、SwiftUI 和 AppKit。需要 Apple Silicon Mac 和带 Swift 6 编译器的 Xcode。构建目标为 macOS 14 及以上，已在 Mac mini 2023 基础款 M2（Mac14,3，macOS 27.3）验证。

在仓库根目录运行以下命令。构建脚本会生成图标、编译应用并进行本地签名。

```sh
./build.sh
open build/MeterPaw.app
```

应用启动后常驻菜单栏。若已有旧版在运行，请先退出旧版，避免多个实例同时写入本地数据。

## 测试

```sh
./test.sh
```

在支持的 M2 图形会话中可另行运行 `./test.sh --ui`。界面测试会临时创建菜单栏项目，使用模拟额度并切换中英文面板。预览输出至 `build/previews/`，包含设备读数，分享前请检查。

## 兼容性和隐私

- AppleSMC、HID、IOReport 读数依赖机型及系统版本。芯片分项功耗仅适配指定的 M2 驱动。原始测点可能重复，风扇反馈为零时无法确认实际转速。工具只读硬件状态。
- 用电量按应用运行期间的有效功率样本估算。媒体引擎功耗缺测时显示驱动电源档位，档位无法换算为使用率。
- 新装默认关闭 Codex，用户可主动启用。账户同步会通过已登录的本机 CLI 联网查询。可在「设置 → 通用」改为仅本机记录或关闭额度读取。应用不保存登录凭据或对话内容。历史数据留在本机。
- 本仓库只收录源码、构建工具、测试与文档。运行记录、历史数据库、构建产物和回退副本不随仓库发布。

## 项目结构

| 路径 | 内容 |
| --- | --- |
| [Sources/MeterPaw](Sources/MeterPaw) | 应用入口、界面、硬件采集、历史及额度同步 |
| [Resources](Resources) | 应用配置 |
| [Tools](Tools) | 图标生成器、JSON 指标示例 |
| [Tests](Tests) | 离线回归测试 |
| [Docs](Docs) | 使用指南与界面预览 |

[使用指南](Docs/UserGuide.md) · [实施计划](PLANS.md) · [产品规格](SPEC.md) · [验证记录](VALIDATION.md)

## 打包与协作

运行 `./package.sh` 生成并验证 arm64 ZIP、DMG 和 SHA-256 清单。输出在 `build/distribution/`。自动构建仅测试和打包。发布工作流须手动触发，仅允许在本私有仓库使用与 main 当前提交匹配的版本标签。

[参与贡献](CONTRIBUTING.md) · [安全报告](SECURITY.md) · [隐私说明](PRIVACY.md)

[版本记录](CHANGELOG.md)
