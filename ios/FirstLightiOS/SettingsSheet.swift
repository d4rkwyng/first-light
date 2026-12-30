import SwiftUI

/// The iOS settings sheet: the Mac's Machine, Sound and View menu switches
/// (FirstLightApp.swift), paste, and the guided tour. Each switch is bound to
/// the same `MachineController` / `SoundEngine` property the Mac menu item
/// sets, and saved through `BenchSettings` (UserDefaults; the keys are listed
/// there) so it survives a relaunch. `IOSRootView` applies the saved values at
/// launch.
///
/// Sounds follow the ring/silent switch: the app's audio session is
/// `.ambient` (FirstLightiOSApp.swift).
struct SettingsSheet: View {
    let controller: MachineController
    let dismiss: () -> Void
    /// Close the sheet and show the welcome card again.
    let showWelcome: () -> Void
    /// Close the sheet and start the iOS "Operate It" tour.
    let startTour: () -> Void

    @ViewState private var values: BenchSettings.Values
    @ViewState private var powerOnAtLaunch: Bool

    init(controller: MachineController, dismiss: @escaping () -> Void,
         showWelcome: @escaping () -> Void, startTour: @escaping () -> Void) {
        self.controller = controller
        self.dismiss = dismiss
        self.showWelcome = showWelcome
        self.startTour = startTour
        _values = ViewState(initialValue: BenchSettings.values(of: controller))
        _powerOnAtLaunch = ViewState(initialValue: BenchSettings.powerOnAtLaunch())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    toggle("Sound", $values.sound, id: "setting-sound")
                    toggle("Key Clicks", $values.keyClicks, id: "setting-key-clicks")
                        .disabled(!values.sound)
                    toggle("Persistent Power Hum", $values.persistentHum, id: "setting-hum")
                        .disabled(!values.sound)
                    toggle("CRT Flyback Whine (15.7 kHz)", $values.flybackWhine, id: "setting-flyback")
                        .disabled(!values.sound)
                } header: {
                    Text("Sound")
                } footer: {
                    Text("Sounds follow the ring/silent switch and play along with other audio.")
                }

                Section("Machine") {
                    toggle("Power On at Launch", $powerOnAtLaunch, id: "setting-power-on-launch")
                    Picker("CPU Speed", selection: $values.turboFactor) {
                        Text("Authentic, 1.023 MHz").tag(1)
                        Text("Turbo ×10").tag(10)
                        Text("Turbo ×100").tag(100)
                    }
                    .accessibilityIdentifier("setting-speed")
                }

                Section("Display") {
                    toggle("CRT Effects", $values.crtEffects, id: "setting-crt")
                    toggle("Lighting Effects", $values.lightingEffects, id: "setting-lighting")
                }

                Section {
                    HStack {
                        Text("Paste into Apple-1")
                        Spacer()
                        PasteButton(payloadType: String.self) { strings in
                            paste(strings.joined(separator: "\n"))
                        }
                        .labelStyle(.titleAndIcon)
                        .disabled(!controller.powered)
                        .accessibilityIdentifier("setting-paste")
                    }
                } header: {
                    Text("Keyboard")
                } footer: {
                    Text(controller.powered
                         ? "Types the clipboard into the Apple-1 at typing speed, up to 2,000 characters, as the Mac's Paste into Apple-1 does. Command-V on a hardware keyboard does the same."
                         : "Switch the Apple-1 on to paste into it.")
                }

                Section {
                    Button("Show the Welcome Card", action: showWelcome)
                        .accessibilityIdentifier("setting-welcome")
                    ForEach(Array(Tutorial.phoneTracks(softwareLibrary: SoftwareGate.current).enumerated()),
                            id: \.offset) { _, entry in
                        if entry.runsOnPhone {
                            Button(action: startTour) {
                                trackRow(entry.track, note: nil)
                            }
                            .accessibilityIdentifier("setting-tour-operate")
                        } else {
                            trackRow(entry.track, note: "On the Mac")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Guided Tour")
                }
            }
            .accessibilityIdentifier("settings-sheet")
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .keepsNavigationBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss).accessibilityIdentifier("settings-done")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: values) { old, new in
            BenchSettings.apply(new, to: controller)
            BenchSettings.save(new)
            // a loop already playing must not outlive its switch
            if (old.sound && !new.sound) || (old.persistentHum && !new.persistentHum) {
                controller.sound.stopLoops()
            }
        }
        .onChange(of: powerOnAtLaunch) { _, on in
            UserDefaults.standard.set(on, forKey: BenchSettings.Key.powerOnAtLaunch)
        }
    }

    private func paste(_ text: String) {
        controller.paste(text: text)
        dismiss()   // show the tube while the text types in
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>, id: String) -> some View {
        Toggle(title, isOn: isOn).accessibilityIdentifier(id)
    }

    private func trackRow(_ track: TutorialTrack, note: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                Text(track.blurb).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let note {
                Text(note).font(.footnote)
            } else {
                Image(systemName: "play.circle")
            }
        }
        .contentShape(Rectangle())
    }
}

extension View {
    /// Keep Done in reach. On a short screen (a closed iPhone Duo) iOS 27 hides
    /// the navigation bar as soon as the sheet scrolls.
    @ViewBuilder func keepsNavigationBar() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
