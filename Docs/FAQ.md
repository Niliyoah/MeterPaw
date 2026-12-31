# FAQ / 常见问题

### Where is the app? / 应用在哪里？

MeterPaw lives in the menu bar. When the bar is crowded, quit a duplicate copy or select fewer readings and two rows. With metrics hidden, look for the paw.

应用常驻菜单栏。找不到时先确认只启动一个副本，减少显示项目或切换双行。隐藏全部指标后可点击爪印。

### Why are readings missing? / 为什么有些数值为空？

A dash indicates missing data. Some counters need a second sample after wake. The system’s private sensor interfaces vary by hardware and macOS. See [device coverage](Compatibility.md).

横线表示暂无读数，唤醒后部分指标需要两个采样点。请核对机型和系统版本，候选测点不保证对应具体核心。

### Does it need Codex? / 必须安装 Codex 吗？

No. Hardware monitoring works independently. Local quota mode reads local events and may lag until a new event arrives. Account sync contacts the service via your installed CLI. A change of account can mix history.

无需安装。仅本机模式等待新额度事件，账户同步通过本机 CLI 联网。切换账户可能混合历史。可在设置中关闭读取或清空历史，见[隐私说明](../PRIVACY.md)。

### Why does macOS block the package? / 为什么系统拦截安装包？

Current test builds use ad-hoc signing. Keep macOS protections enabled and follow the [source build instructions](Installation.md).

当前测试包使用本地签名，建议保留系统保护并从源码构建。安装、回退和删除数据见[安装指南](Installation.md)。
