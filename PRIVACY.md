# Privacy / 隐私

MeterPaw runs locally. There is no built-in analytics, telemetry or automatic diagnostic upload. The panel can show process names, interface addresses and filenames. Review screenshots before sharing. Hardware history, saved probe averages and quota values are stored for seven days in `~/Library/Application Support/MeterPaw/history.sqlite`. Preferences include selected paths, network totals and recent energy totals. Cleanup runs while the app is running.

Codex is off on fresh installs. An upgrade restores online sync only when saved settings enable quota access and specify a supported interval. Turning access off resets that interval. Local mode reads files under `~/.codex/sessions` for timestamps, limits and resets. The app does not store prompt text or login credentials. Account sync calls the installed Codex CLI using its signed-in session and may contact OpenAI. Account changes can mix history. Turning off quota access stops further refreshes. In Settings → Extras you can clear the app’s history and stop quota collection. This does not erase the original sessions or preferences. Diagnostic exports are manual.

应用不自动上传诊断或使用分析数据。分享截图前请检查进程、IP 与文件名。硬件、收藏测点和额度历史仅在本机保存七天，应用运行时清理。偏好项还包括所选文件路径、流量与用电汇总。

新装默认关闭 Codex。仅当旧设置明确启用读取且记录有效同步间隔时，升级才恢复联网。关闭读取或清空历史后再开，默认仅本机。本机模式会扫描本地会话文件中的额度事件，只保存时间、比例和重置数据。账户同步会通过已登录的本机 CLI 联系 OpenAI。应用不保存对话或凭据。不同账号的记录可能混合。「设置 → 扩展」可清除本应用历史并停止额度读取，不会修改原始会话或删除用户配置。诊断仅由用户主动导出。

### Upgrading from ThermoBar / 从旧版升级

MeterPaw keeps the existing preferences domain `local.niliyoah.ThermoBar`. If there is no MeterPaw database and `~/Library/Application Support/ThermoBar/history.sqlite` exists, the app continues using that file in place. No history is copied or merged.

新装的历史库位于 `~/Library/Application Support/MeterPaw/history.sqlite`。如果新目录中没有数据库，应用会继续使用已有的 ThermoBar 历史库，原地读写，不复制或合并。偏好设置沿用原标识。
