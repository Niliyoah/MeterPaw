# Hardware compatibility / 硬件兼容性

| Platform | Hardware features | Validation |
| --- | --- | --- |
| Mac mini M2 (Mac14,3) | Eight CPU and two GPU points, PMU ranges, NAND, power, fan feedback, advanced keys | Tested on macOS 27.3 |
| Other M2 and M1, M3, M4, M5 families | Candidate SMC temperature keys, separate from logical CPU load | Profiles tested with fixtures only |
| Other Apple Silicon | Available system metrics and core load, no assumed temperature mapping | Untested |
| Intel | No x86_64 executable | Unsupported |

The deployment target is macOS 14. The compiler, SwiftUI runtime, AppleSMC, IOHID and IOReport interfaces can vary across versions. The extra chip-energy counters require the matched macOS 27 driver. A missing value means unavailable. A zero fan feedback signal cannot confirm a stopped fan. Media power state is not utilization. Measured power is not wall-socket consumption.

仅 Mac14,3 在 macOS 27.3 实机验证。M1 至 M5 其他型号使用候选测点，未校准其物理位置，不能根据顺序推断逻辑核心。未知 Apple Silicon 机型保留可用系统指标。Intel 不在本构建范围内。

## Reporting a device

Open Settings → Extras → Export JSON. Check the file yourself before sharing it with a maintainer. Include the application version and describe the missing or unexpected values. Never attach a full system report, account logs or database.

在「设置 → 扩展」手动导出诊断，核对 JSON 后再提交。只需补充应用版本和异常现象。请勿上传完整系统报告、账号日志或历史库。

### Missing readings / 缺测排查

If all temperatures are unavailable, check the model and the status above the readings. Other system metrics can still be sampled. A dash means missing data. Sensor order is preserved across gaps. On an unverified device, compare trends before drawing conclusions about individual cores.

导出 JSON 仅含应用版本、机型、芯片、系统版本、验证状态以及 CPU/GPU 测点可用性，不含原始温度。若整组温度缺失，先检查机型与提示，继续使用占用等基础指标。请在反馈时注明休眠唤醒、供电方式以及缺测能否复现。
