import SwiftUI

struct MetricGraph: View {
    let name: String
    let value: String
    let field: KeyPath<Sample,Double?>
    let color: Color
    let samples: [Sample]
    var body: some View {
        VStack(spacing:8) {
            LabeledContent(name,value:value).monospacedDigit()
            Trace(samples:samples,field:field,color:color).frame(height:48)
        }.tile()
    }
}
struct MemoryPage: View {
    let sample: Sample
    let samples: [Sample]
    var body: some View {
        let m = sample.usage.detail
        MetricGraph(name:"内存占用 · 60 秒",value:Usage.percent(sample.memoryPercent),field:\.memoryPercent,color:.indigo,samples:samples)
        VStack(spacing:10) {
            HStack {
                Text("内存压力")
                Spacer()
                Circle().fill(m.pressure == 1 ? Color.green : m.pressure == 2 ? Color.orange : m.pressure == 4 ? Color.red : Color.gray).frame(width:8,height:8)
                Text(m.state)
            }
            Divider()
            LabeledContent("应用内存（估算）",value:MemoryDetail.size(m.app))
            LabeledContent("锁定内存",value:MemoryDetail.size(m.wired))
            LabeledContent("已压缩",value:MemoryDetail.size(m.compressed))
            LabeledContent("文件缓存",value:MemoryDetail.size(m.cache))
            Divider()
            LabeledContent("交换空间",value:MemoryDetail.size(m.swap)+" / "+MemoryDetail.size(m.swapTotal))
        }.monospacedDigit().tile()
    }
}
struct StoragePage: View {
    let sample: Sample
    let samples: [Sample]
    var body: some View {
        let d = sample.usage.disk
        VStack(spacing:10) {
            LabeledContent("启动盘",value:Usage.percent(d?.percent))
            LabeledContent("已用 / 总量",value:d?.description(unit:1e9,label:"GB") ?? "—")
            LabeledContent("SSD 温度 · TH0x", value:Sample.temp(sample.energy.nand))
            LabeledContent("可用空间",value:d.map { String(format:"%.2f GB",($0.total-$0.used)/1e9) } ?? "—")
        }.monospacedDigit().tile()
        MetricGraph(name:"内置 SSD 读取 · 60 秒",value:Rates.format(sample.readRate),field:\.readRate,color:.blue,samples:samples)
        MetricGraph(name:"内置 SSD 写入 · 60 秒",value:Rates.format(sample.writeRate),field:\.writeRate,color:.orange,samples:samples)
    }
}
struct CorePage: View {
    let sample: Sample
    var body: some View {
        let loads = sample.usage.cores
        VStack(spacing:9) {
            HStack {
                Text("CPU 最高测点").fontWeight(.medium)
                Spacer()
                Text(Sample.temp(sample.peak)).foregroundStyle(.orange)
            }
            Divider()
            ForEach(0..<8,id:\.self) { i in
                let load = loads.indices.contains(i) ? loads[i] : nil
                HStack(spacing:10) {
                    Text((i < 4 ? "E" : "P") + String(i%4+1)).frame(width:20,alignment:.leading)
                    ProgressView(value:load ?? 0,total:100).tint(i < 4 ? .teal : .orange).opacity(load == nil ? 0.25 : 1)
                    Text(Usage.percent(load)).frame(width:43,alignment:.trailing)
                    Text(Sample.temp(sample.temperature(cpu:true,index:i))).frame(width:69,alignment:.trailing)
                }.help("AppleSMC · " + Sensors.cpuKeys[i])
            }
            Divider()
            HStack {
                Text("能效核心  " + Usage.percent(sample.group(0)))
                Spacer()
                Text("性能核心  " + Usage.percent(sample.group(4)))
            }.foregroundStyle(.secondary)
        }.font(.system(size:12)).monospacedDigit().tile()
        HStack {
            ForEach(0..<2,id:\.self) { i in
                if i == 1 { Divider() }
                LabeledContent("GPU 测点 " + String(i+1),value:Sample.temp(sample.temperature(cpu:false,index:i))).help(Sensors.gpuKeys[i])
            }
        }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true).tile()
    }
}
