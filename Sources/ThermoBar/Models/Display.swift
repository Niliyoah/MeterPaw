import Foundation
import os

enum AppLanguage:String,Codable { case system,zh,en }
enum PriceCurrency:String,Codable,CaseIterable { case CNY,USD,EUR,GBP }

// A sampling thread can format an error while SwiftUI is changing settings.
enum Display {
    private struct State:Sendable {
        var english = false
        var fahrenheit = false
    }
    private static let state = OSAllocatedUnfairLock(initialState:State())
    static func configure(_ settings:Preferences) {
        let systemEnglish = !(Locale.preferredLanguages.first?.hasPrefix("zh") ?? false)
        let en = settings.language == .system ? systemEnglish : settings.language == .en
        state.withLock { $0 = State(english:en,fahrenheit:settings.fahrenheit) }
    }
    static var english:Bool { state.withLock { $0.english } }
    static var fahrenheit:Bool { state.withLock { $0.fahrenheit } }
    static var unit:String { fahrenheit ? "°F" : "°C" }
    static func temperature(_ value:Double) -> Double { fahrenheit ? value*1.8+32 : value }
    static func celsius(_ value:Double) -> Double { fahrenheit ? (value-32)/1.8 : value }
}
