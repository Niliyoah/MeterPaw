import SwiftUI

// Place the shape on the padded label. Padding outside a Button doesn't enlarge its target.
struct PanelActionStyle: ButtonStyle {
    var quiet = false
    var icon = false
    func makeBody(configuration: Configuration) -> some View {
        Surface(label:configuration.label, pressed:configuration.isPressed, quiet:quiet, icon:icon)
    }
    private struct Surface: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let quiet: Bool
        let icon: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false
        var body: some View {
            label
                .padding(.horizontal, icon ? 0 : 10)
                .frame(minWidth:36, minHeight:36)
                .background(Color.primary.opacity(pressed ? 0.19 : hovered && enabled ? 0.13 : quiet ? 0 : 0.065),
                            in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.42)
                .onHover { hovered = $0 }
                .onDisappear { hovered = false }
        }
    }
}

struct PanelToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing:8) {
                configuration.label
                Spacer(minLength:2)
                Image(systemName:configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size:17, weight:.medium))
                    .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal,4)
        }
        .buttonStyle(PanelActionStyle(quiet:true, icon:true))
        .accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}

struct PanelMenuRow<Options:View>: View {
    let title: String
    let value: String
    var symbol: String? = nil
    @ViewBuilder let options: () -> Options
    var body: some View {
        Menu {
            options()
        } label: {
            HStack(spacing:8) {
                if let symbol { Image(systemName:symbol).frame(width:20) }
                Text(title)
                Spacer(minLength:4)
                Text(value).foregroundStyle(.secondary)
                Image(systemName:"chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .menuIndicator(.hidden)
        .menuStyle(.button)
        .buttonStyle(PanelActionStyle())
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .controlProbe(title + "菜单")
    }
}

struct PanelStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let suffix: String
    var prefix = ""
    var step = 1

    private var displayed:String {
        if suffix == "°C" { return Sample.temp(Double(value)) }
        return "\(value) \(suffix)"
    }
    private func change(_ up: Bool) -> some View {
        let name = title + (up ? L("增加") : L("减少"))
        return Button {
            value = min(range.upperBound,max(range.lowerBound,value + (up ? step : -step)))
        } label: {
            Image(systemName:up ? "plus" : "minus").font(.system(size:13,weight:.medium))
        }
        .buttonStyle(PanelActionStyle(icon:true))
        .buttonRepeatBehavior(.enabled)
        .disabled(up ? value >= range.upperBound : value <= range.lowerBound)
        .accessibilityLabel(name)
        .accessibilityValue(displayed)
        .help(name)
        .controlProbe(name)
    }
    var body: some View {
        HStack(spacing:4) {
            change(false)
            Text(prefix + displayed).minimumScaleFactor(0.75).monospacedDigit()
                .lineLimit(1).frame(width:78)
            change(true)
        }
        .fixedSize()
    }
}

extension View {
    // Integration tests locate actual controls after scrolling and resizing.
    @ViewBuilder func controlProbe(_ name:String) -> some View {
        #if CHECK
        self.onGeometryChange(for:CGRect.self) { $0.frame(in:.named("panel")) } action: {
            SettingFrames.rows[name] = $0
        }
        #else
        self
        #endif
    }
}
