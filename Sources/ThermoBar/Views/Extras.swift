import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct MetricFile: Codable {
    struct Row: Codable { let title, formattedValue: String }
    let title: String
    let metricsBarValue: String?
    let metrics: [Row]
    static func read(_ path: String) -> MetricFile? {
        guard !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath:path)
        guard let props = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
              props.isRegularFile == true, let size = props.fileSize, (1...65536).contains(size),
              let f = try? FileHandle(forReadingFrom:url) else { return nil }
        defer { try? f.close() }
        guard let data = try? f.read(upToCount:65537), data.count <= 65536,
              let item = try? JSONDecoder().decode(Self.self,from:data),
              !item.title.isEmpty, item.title.count <= 40, item.metrics.count <= 12,
              item.metrics.allSatisfy({ $0.title.count <= 50 && $0.formattedValue.count <= 80 }),
              (item.metricsBarValue?.count ?? 0) <= 20 else { return nil }
        return item
    }
    var short: String? {
        guard let raw = metricsBarValue, !raw.isEmpty, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        return String(raw.prefix(12))
    }
}

struct PowerPage: View {
    let sample: Sample
    var body: some View {
        let e = sample.energy
        VStack(spacing:5) {
            HStack { Text(L("平均功耗")).font(.headline); Spacer(); Text(L("本次采样间隔")).font(.caption).foregroundStyle(.secondary) }
            LabeledContent("CPU",value:Energy.watts(e.cpu))
            LabeledContent("GPU",value:Energy.watts(e.gpu))
            LabeledContent(L("芯片整体"),value:Energy.watts(e.chip))
            LabeledContent(L("系统输入 · PSTR"),value:Energy.watts(e.system))
        }.monospacedDigit().tile()
        VStack(spacing:5) {
            HStack { Text(L("引擎与内存")).font(.headline); Spacer(); Text(L("独立计数器")).font(.caption).foregroundStyle(.secondary) }
            LabeledContent(L("统一内存"),value:e.ram.text)
            LabeledContent(L("神经网络引擎 · ANE"),value:e.ane.text)
            LabeledContent(L("视频编码 · AVE"),value:e.encoder.mediaText)
            LabeledContent(L("视频解码 · VDEC"),value:e.decoder.mediaText)
        }.monospacedDigit().tile()
        VStack(spacing:5) {
            HStack { Text(L("活跃频率")).font(.headline); Spacer(); Text(L("按驻留时间加权")).font(.caption).foregroundStyle(.secondary) }
            LabeledContent(L("能效核心"),value:Energy.mhz(e.efficiency))
            LabeledContent(L("性能核心"),value:Energy.mhz(e.performance))
            LabeledContent("GPU",value:Energy.mhz(e.graphics))
            LabeledContent(L("风扇 · F0Ac"),value:sample.cooling.feedback)
        }.monospacedDigit().tile()
        Text(L("功耗为估算值，各项不可相加。媒体功耗缺测时显示驱动电源档位（当前 / 最高），档位无法代表占用率。"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct Extras: View {
    @ObservedObject var monitor: Monitor
    @State private var exportNote = ""
    @State private var confirm = false
    @State private var result = ""
    @State private var note = ""
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            SettingChoices(title:L("菜单栏角色"), selection:$monitor.options.runner,
                           items:[(0,L("关闭")),(1,L("跳跳兔")),(2,L("自定义"))])
            HStack {
                Button(L("导入 PNG 帧…")) {
                    #if CHECK
                    SettingFrames.intercepted = "导入 PNG 帧…"
                    #else
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.png]; p.allowsMultipleSelection = true
                    p.begin { response in
                        guard response == .OK else { return }
                        let paths = p.urls.map(\.path).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                        guard Runner.frames(paths) != nil else { note = L("请选 2–24 张、每张不超过 256 × 256 的 PNG。"); return }
                        monitor.options.frames = paths
                        monitor.options.runner = 2
                        note = ""
                    }
                    #endif
                }.controlProbe("导入 PNG 帧…")
                if !monitor.options.frames.isEmpty {
                    Button(L("移除帧")) { monitor.options.runner = 0; monitor.options.frames = [] }
                }
            }.buttonStyle(PanelActionStyle())
            if !note.isEmpty { Text(note).foregroundStyle(.orange) }
            if monitor.options.runner == 2 && !monitor.frameReady { Text(L("未找到有效帧，暂用跳跳兔。")).foregroundStyle(.orange) }
            Text(L("按 CPU 负载变速。自定义帧按文件名顺序播放，跟随系统减少动态效果设置。")).font(.caption).foregroundStyle(.secondary)
        }.tile()
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(L("本地 JSON 指标")).font(.headline)
                Spacer()
                Button(L("选取文件…")) {
                    #if CHECK
                    SettingFrames.intercepted = "选取文件…"
                    #else
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.json]
                    p.begin { response in
                        if response == .OK, let url = p.url { monitor.options.source = url.path }
                    }
                    #endif
                }.controlProbe("选取文件…")
            }.buttonStyle(PanelActionStyle())
            if monitor.options.source.isEmpty {
                Text(L("可读取 title、metricsBarValue 及 metrics 中的 title、formattedValue。仅显示文本，文件上限 64 KiB。")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(URL(fileURLWithPath:monitor.options.source).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Toggle(L("在菜单栏显示简值"),isOn:$monitor.options.showFile)
                if monitor.latest.custom == nil { Text(L("等待读取或格式无效")).foregroundStyle(.orange) }
                Button(L("断开文件")) { monitor.options.source = ""; monitor.options.showFile = false }.buttonStyle(PanelActionStyle())
            }
        }.tile()
        VStack(alignment:.leading,spacing:8) {
            Text(L("传感器诊断")).font(.headline)
            Text(L("只导出机型、芯片、系统版本和候选测点可用性。文件保存在本机。")).font(.caption).foregroundStyle(.secondary)
            Button(L("导出诊断 JSON…")) {
                let report = SensorReport(.current,monitor.latest)
                #if CHECK
                SettingFrames.intercepted = "diagnostic"
                #else
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.json]
                panel.nameFieldStringValue = "ThermoBar-Sensors.json"
                panel.begin { response in
                    guard response == .OK, let url = panel.url else { return }
                    do {
                        try report.data().write(to:url,options:.atomic)
                        exportNote = L("已保存诊断")
                    } catch { exportNote = error.localizedDescription }
                }
                #endif
            }.buttonStyle(PanelActionStyle()).disabled(monitor.samples.isEmpty)
            if !exportNote.isEmpty { Text(exportNote).font(.caption) }
        }.frame(maxWidth:.infinity,alignment:.leading).tile()
        VStack(alignment:.leading,spacing:8) {
            Text(L("本机历史")).font(.headline)
            if confirm {
                Text(L("清除硬件、额度、测点、用电和流量记录，并关闭额度读取？原始会话文件不受影响。"))
                HStack {
                    Button(L("取消")) { confirm = false }
                    Button(L("确认清除"),role:.destructive) {
                        result = monitor.clearHistory?() == true ? L("历史已清除") : L("清理未完成，请重试")
                        confirm = false
                    }
                }
            } else {
                Button(L("清除历史…")) { confirm = true; result = "" }
                if !result.isEmpty { Text(result) }
            }
        }.buttonStyle(PanelActionStyle()).frame(maxWidth:.infinity,alignment:.leading).tile()
    }
}

@MainActor final class Runner {
    private var paths = [String]()
    private var images = [NSImage]()
    private var clock:Timer?
    private var phase = 0
    private var delay = 0.0
    private var base:NSImage?
    private var mode = 0
    private weak var button:NSStatusBarButton?
    static func frames(_ paths:[String]) -> [NSImage]? {
        guard (2...24).contains(paths.count) else { return nil }
        var result = [NSImage]()
        for path in paths {
            let url = URL(fileURLWithPath:path)
            guard let props = try? url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]), props.isRegularFile == true,
                  (props.fileSize ?? .max) < 1048576,
                  let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                  CGImageSourceGetType(src) as String? == UTType.png.identifier,
                  let meta = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                  let w = meta[kCGImagePropertyPixelWidth] as? Int, let h = meta[kCGImagePropertyPixelHeight] as? Int,
                  (1...256).contains(w), (1...256).contains(h),
                  let cg = CGImageSourceCreateImageAtIndex(src,0,nil) else { return nil }
            result.append(NSImage(cgImage:cg,size:NSSize(width:w,height:h)))
        }
        return result
    }
    func stop() { clock?.invalidate(); clock = nil; delay = 0 }
    func show(_ status:NSStatusBarButton, _ text:NSImage?, _ p:Preferences, _ load:Double?) -> Bool {
        button = status; base = text; mode = p.runner
        if paths != p.frames { paths = p.frames; images = Self.frames(paths) ?? [] }
        let pause = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let speed = pause ? 0 : 1 / (3 + floor((load ?? 0)/15))
        if speed != delay {
            stop()
            delay = speed
            if speed > 0 {
                let t = Timer(timeInterval:speed,target:self,selector:#selector(step),userInfo:nil,repeats:true)
                t.tolerance = speed*0.15
                clock = t; RunLoop.main.add(t,forMode:.common)
            }
        }
        if pause { phase = 0 }
        draw()
        return !images.isEmpty
    }
    @objc private func step() { phase = (phase+1)%720720; draw() }
    private func draw() {
        let custom = mode == 2 && !images.isEmpty ? images[phase % images.count] : nil
        let frame = phase%8, text = base
        let h = max(20,text?.size.height ?? 0)
        let box = NSSize(width:(text?.size.width ?? 0)+(text == nil ? 24 : 29),height:h)
        let template = custom == nil && (text?.isTemplate ?? true)
        let composite = NSImage(size:box,flipped:false) { _ in
            if let text {
                let rect = NSRect(x:29,y:(h-text.size.height)/2,width:text.size.width,height:text.size.height)
                text.draw(in:rect)
                if text.isTemplate && !template { NSColor.labelColor.setFill(); rect.fill(using:.sourceAtop) }
            }
            if let custom {
                let scale = min(24/custom.size.width,18/custom.size.height)
                let w = custom.size.width*scale, y = custom.size.height*scale
                custom.draw(in:NSRect(x:(24-w)/2,y:(h-y)/2,width:w,height:y))
            } else {
                // The body lifts through push-off, flight and landing. Ears trail during flight.
                let lift = CGFloat([0,0,1,3,4,3,1,0][frame])+(h-20)/2
                let stretch = CGFloat([0,1,2,3,3,2,1,0][frame])
                let ink = template ? NSColor.black : NSColor.labelColor
                ink.setFill(); ink.setStroke()
                func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ height:CGFloat) {
                    NSBezierPath(ovalIn:CGRect(x:x,y:y+lift,width:w,height:height)).fill()
                }
                oval(2,6,4,4); oval(5,3,12,9); oval(14,6,8,8)
                let ears = NSBezierPath()
                ears.move(to:CGPoint(x:17,y:11+lift)); ears.line(to:CGPoint(x:13-stretch,y:15+lift))
                ears.move(to:CGPoint(x:17,y:10+lift)); ears.line(to:CGPoint(x:10-stretch,y:12+lift))
                ears.lineWidth = 2.1; ears.lineCapStyle = .round; ears.stroke()
                oval(6-stretch,1.6,6,3); oval(13+stretch,2,5,2.5)
                NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
                oval(18,10,1.6,1.6)
                NSGraphicsContext.current?.cgContext.setBlendMode(.normal)
            }
            return true
        }
        composite.isTemplate = template
        button?.image = composite
    }
}
