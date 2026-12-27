import ActivityKit
import Foundation

struct CinoIslandAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var cat: String
        var accentHex: String
        var clock24h: Bool
        var showSeconds: Bool
        var preview: String
        var status: String
    }

    var appName: String
}
