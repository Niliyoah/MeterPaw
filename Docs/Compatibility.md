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
