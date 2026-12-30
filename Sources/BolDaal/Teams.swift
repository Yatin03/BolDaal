import CoreAudio
import Foundation

/// Decides when a call starts and ends from whether Teams is using the microphone or playing sound.
struct CallDetector {
    private(set) var inCall = false
    private var seconds = 0.0 // how long the opposite state has lasted

    mutating func update(mic: Bool, playing: Bool, elapsed: Double) {
        // A ringtone only plays, so starting needs the microphone. Muting may release it, so ending needs both off.
        let changing = inCall ? !mic && !playing : mic
        seconds = changing ? seconds + elapsed : 0
        if seconds >= (inCall ? 15 : 5) {
            inCall.toggle()
            seconds = 0
        }
    }
}

enum Teams {
    /// The desktop app only: in a browser, a call looks like any other tab.
    static func audioUse() -> (mic: Bool, playing: Bool) {
        var address = property(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return (false, false) }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return (false, false) }
        let teams = processes.filter { bundleID($0).hasPrefix("com.microsoft.teams") }
        return (teams.contains { isOn($0, kAudioProcessPropertyIsRunningInput) },
                teams.contains { isOn($0, kAudioProcessPropertyIsRunningOutput) })
    }

    private static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isOn(_ process: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = property(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func bundleID(_ process: AudioObjectID) -> String {
        var address = property(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
