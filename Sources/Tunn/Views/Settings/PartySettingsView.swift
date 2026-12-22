import SwiftUI

struct PartySettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var party: PartyMode
    @ObservedObject var hue: HueController
    let theme: SettingsTheme

    var body: some View {
        SettingsCard(title: "Party Mode", theme: theme) {
            Button { party.toggle() } label: {
                Label(party.isOn ? "Stop the Party" : "Start the Party", systemImage: party.isOn ? "stop.fill" : "party.popper.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.16, green: 0.40, blue: 0.82), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Press P here, or ⌃⌥P from any app")
            if let status { note(status) }
            Picker("Screen", selection: $settings.partyScreen) {
                Text("Automatic").tag("")
                ForEach(names, id: \.self) { Text($0).tag($0) }
            }
            Toggle("New look for every song", isOn: $settings.partyChangesLook)
            note("Connect a TV with a cable or AirPlay first. Automatic uses it as soon as it appears.")
            SettingsPillButton(title: "Connect a TV…", theme: theme) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) }
            }
        }
        HueSettingsCard(settings: settings, hue: hue, theme: theme)
    }

    /// Keeps the chosen TV in the list while it is off.
    private var names: [String] {
        let connected = party.screens.map(\.name)
        let chosen = settings.partyScreen
        return (connected + (chosen.isEmpty || connected.contains(chosen) ? [] : [chosen])).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private var status: String? {
        switch party.phase {
        case .off: return nil
        case .on(let screen): return "Showing on \(screen). Press P or Esc to stop."
        case .waiting(let screen): return "Waiting for \(screen) to be turned on."
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(theme.ink.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
    }
}

struct HueSettingsCard: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hue: HueController
    let theme: SettingsTheme

    @State private var address = ""

    var body: some View {
        SettingsCard(title: "Philips Hue Lights", theme: theme) {
            switch hue.phase {
            case .unpaired: connect
            case .searching: ProgressView("Looking for your bridge…").controlSize(.small)
            case .waitingForButton:
                ProgressView("Press the round button on the bridge").controlSize(.small)
                SettingsPillButton(title: "Cancel", theme: theme) { hue.cancelPairing() }
            case .ready, .starting, .running: options
            }
            if let problem = hue.problem {
                Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: hue.isPaired) { if hue.isPaired, hue.targets.isEmpty { await hue.loadTargets() } }
    }

    @ViewBuilder
    private var connect: some View {
        note("Your lights take the album's colors and move with the music while Party Mode is on.")
        warning
        SettingsPillButton(title: "Find My Bridge", theme: theme) { hue.findBridges() }
        ForEach(hue.found) { bridge in
            SettingsPillButton(title: "Connect to \(bridge.host)", theme: theme) { hue.pair(with: bridge.host) }
        }
        HStack(spacing: 8) {
            TextField("Bridge IP address", text: $address)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(theme.control, in: Capsule())
                .onSubmit { hue.pair(typed: address) }
            SettingsPillButton(title: "Connect", theme: theme) { hue.pair(typed: address) }
        }
    }

    @ViewBuilder
    private var options: some View {
        Toggle("Lights follow the party", isOn: $settings.hueEnabled)
        if !hue.targets.isEmpty {
            Picker("Lights", selection: Binding(get: { hue.target?.id ?? "" }, set: { settings.hueTarget = $0 })) {
                ForEach(hue.targets) { Text($0.isArea ? "\($0.name) (in time)" : "\($0.name) (slow colors)").tag($0.id) }
            }
            if hue.target?.isArea == true {
                Toggle("Swell on the beat", isOn: $settings.huePulses)
                warning
            } else {
                note("To follow the beat, make an Entertainment Area with these lights in the Hue app, then refresh.")
            }
        }
        SettingsSlider(title: "Brightness", value: $settings.hueBrightness, range: 0.2...1, suffix: "×", decimals: 2, theme: theme)
        HStack {
            SettingsPillButton(title: "Refresh", theme: theme) { Task { await hue.loadTargets() } }
            SettingsPillButton(title: "Forget Bridge", theme: theme) { hue.forget() }
        }
        note("Changes to these choices apply the next time the party starts. Not made or endorsed by Philips or Signify.")
    }

    private var warning: some View {
        Label("Lights that change with music can affect people with photosensitive epilepsy. The app limits speed and depth, but ask your guests first.",
              systemImage: "exclamationmark.triangle")
            .font(.caption).fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(theme.ink.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
    }
}
