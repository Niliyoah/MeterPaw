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
    }
}
