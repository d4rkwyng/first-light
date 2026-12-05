import Foundation

/// The iOS settings sheet's persistence: which UserDefaults key holds each
/// switch, how a stored value is read back, and how the saved values are put
/// onto a `MachineController` at launch.
///
/// Keys shared with the Mac app, same meaning and default:
///   - `powerOnAtLaunch` (Bool, default true): Machine > Power On at Launch.
///   - `tourOffered` (Bool, default false): the welcome card has been shown.
/// iOS-only keys (the Mac menu toggles for these are not persisted; the Mac
/// does not read these keys):
///   - `soundEnabled`, `keyClicks`, `persistentHum`, `flybackWhine`,
///     `crtEffects`, `lightingEffects` (Bool), `turboFactor` (Int: 1, 10, 100).
/// Every default equals the controller's own initial value, so a fresh
/// install behaves exactly like a controller nobody configured.
///
/// Reading never invents a value: a key that is missing, of the wrong type, or
/// out of range (a turbo of 7, a string that is not a yes/no word) reads as
/// the default, not as false or 0.
@MainActor
enum BenchSettings {
    enum Key {
        static let powerOnAtLaunch = "powerOnAtLaunch"
        static let tourOffered = "tourOffered"
        static let sound = "soundEnabled"
        static let keyClicks = "keyClicks"
        static let persistentHum = "persistentHum"
        static let flybackWhine = "flybackWhine"
        static let crtEffects = "crtEffects"
        static let lightingEffects = "lightingEffects"
        static let turboFactor = "turboFactor"
    }

    /// The speeds the Mac's Machine > CPU Speed menu offers.
    static let turboChoices = [1, 10, 100]

    struct Values: Equatable {
        var sound = true
        var keyClicks = true
        var persistentHum = false
        var flybackWhine = false
        var crtEffects = true
        var lightingEffects = true
        var turboFactor = 1
    }

    /// A stored Bool: a real Bool or NSNumber 0/1, or a yes/no word (launch
    /// arguments such as `-tourOffered YES` arrive as strings). Anything else
    /// is the default.
    static func bool(_ key: String, default fallback: Bool, in defaults: UserDefaults) -> Bool {
        switch defaults.object(forKey: key) {
        case let n as NSNumber where n.doubleValue == 0 || n.doubleValue == 1: return n.boolValue
        case let s as String:
            switch s.trimmingCharacters(in: .whitespaces).uppercased() {
            case "YES", "TRUE", "1": return true
            case "NO", "FALSE", "0": return false
            default: return fallback
            }
        default: return fallback
        }
    }

    static func turbo(in defaults: UserDefaults) -> Int {
        let raw: Int?
        switch defaults.object(forKey: Key.turboFactor) {
        case let n as NSNumber: raw = Double(n.intValue) == n.doubleValue ? n.intValue : nil
        case let s as String: raw = Int(s.trimmingCharacters(in: .whitespaces))
        default: raw = nil
        }
        guard let raw, turboChoices.contains(raw) else { return 1 }
        return raw
    }

    static func load(from defaults: UserDefaults = .standard) -> Values {
        let d = Values()
        return Values(
            sound: bool(Key.sound, default: d.sound, in: defaults),
            keyClicks: bool(Key.keyClicks, default: d.keyClicks, in: defaults),
            persistentHum: bool(Key.persistentHum, default: d.persistentHum, in: defaults),
            flybackWhine: bool(Key.flybackWhine, default: d.flybackWhine, in: defaults),
            crtEffects: bool(Key.crtEffects, default: d.crtEffects, in: defaults),
            lightingEffects: bool(Key.lightingEffects, default: d.lightingEffects, in: defaults),
            turboFactor: turbo(in: defaults))
    }

    static func apply(_ v: Values, to c: MachineController) {
        c.sound.enabled = v.sound
        c.sound.keyClicksEnabled = v.keyClicks
        c.sound.persistentHum = v.persistentHum
        c.flybackWhine = v.flybackWhine
        c.crtEffects = v.crtEffects
        c.lightingEffects = v.lightingEffects
        c.turboFactor = v.turboFactor
    }

    /// What the controller is set to now, as stored values.
    static func values(of c: MachineController) -> Values {
        Values(sound: c.sound.enabled, keyClicks: c.sound.keyClicksEnabled,
               persistentHum: c.sound.persistentHum, flybackWhine: c.flybackWhine,
               crtEffects: c.crtEffects, lightingEffects: c.lightingEffects,
               turboFactor: c.turboFactor)
    }

    /// Write every value. A turbo outside `turboChoices` is not written (the
    /// stored value stays what it was).
    static func save(_ v: Values, to defaults: UserDefaults = .standard) {
        defaults.set(v.sound, forKey: Key.sound)
        defaults.set(v.keyClicks, forKey: Key.keyClicks)
        defaults.set(v.persistentHum, forKey: Key.persistentHum)
        defaults.set(v.flybackWhine, forKey: Key.flybackWhine)
        defaults.set(v.crtEffects, forKey: Key.crtEffects)
        defaults.set(v.lightingEffects, forKey: Key.lightingEffects)
        if turboChoices.contains(v.turboFactor) {
            defaults.set(v.turboFactor, forKey: Key.turboFactor)
        }
    }

    static func powerOnAtLaunch(in defaults: UserDefaults = .standard) -> Bool {
        bool(Key.powerOnAtLaunch, default: true, in: defaults)
    }

    static func tourOffered(in defaults: UserDefaults = .standard) -> Bool {
        bool(Key.tourOffered, default: false, in: defaults)
    }
}
