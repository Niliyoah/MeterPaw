import SwiftUI

struct GenericCores:View {
    let sample:Sample
    var body:some View {
        VStack(spacing:8) {
            Text(DeviceProfile.current.chip).font(.headline)
            ForEach(sample.usage.cores.indices,id:\.self) { i in
                LabeledContent("CPU \(i+1)",value:Usage.percent(sample.usage.cores[i]))
            }
        }.monospacedDigit().tile()
        if DeviceProfile.current.hasTemperatures {
            SensorSection(L("候选温度测点"),"thermometer.medium") {
                Text(L("未经实机验证，测点与逻辑核心不一定对应。")).font(.caption)
                ForEach([true,false],id:\.self) { cpu in
                    let keys = cpu ? DeviceProfile.current.cpu : DeviceProfile.current.gpu
                    ForEach(keys.indices,id:\.self) { i in
                        LabeledContent((cpu ? "CPU · " : "GPU · ")+keys[i],
                            value:Sample.temp(sample.temperature(cpu:cpu,index:i)))
                    }
                }
            }
        }
    }
}
