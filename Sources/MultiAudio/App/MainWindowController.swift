import AppKit
import SwiftUI

/// Hosts the native SwiftUI management surface.
final class MainWindowController: NSWindowController {
    private let devices: AudioDeviceService
    private let sessions: SessionStore
    private let settings: SettingsStore
    private let controller: SessionController
    private let onChange: () -> Void

    init(
        devices: AudioDeviceService,
        sessions: SessionStore,
        settings: SettingsStore,
        controller: SessionController,
        onChange: @escaping () -> Void
    ) {
        self.devices = devices
        self.sessions = sessions
        self.settings = settings
        self.controller = controller
        self.onChange = onChange

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MultiAudio"
        window.minSize = NSSize(width: 620, height: 420)
        window.center()
        window.isReleasedWhenClosed = false

        super.init(window: window)

        let view = MultiAudioView(
            devices: devices,
            sessions: sessions,
            settings: settings,
            controller: controller,
            onChange: onChange,
            onSave: { [weak self] in self?.saveSession() }
        )
        window.contentView = NSHostingView(rootView: view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reload() {
        // The SwiftUI view observes the stores directly. Refreshing here creates
        // a menu/window update loop because AppDelegate calls reload while
        // handling objectWillChange from the same device store.
    }

    private func saveSession() {
        let alert = NSAlert()
        alert.messageText = "Save Session"
        alert.informativeText = "Name this multi-output setup."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        let names = controller.selectedDeviceUIDs.compactMap { devices.device(uid: $0)?.name }
        field.stringValue = names.count >= 2 ? "\(names[0]) + \(names[1])" : "Movie Night"
        alert.accessoryView = field

        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                _ = controller.saveCurrentSelectionAsSession(name: name)
                onChange()
            }
        }
    }
}

private struct MultiAudioView: View {
    @ObservedObject var devices: AudioDeviceService
    @ObservedObject var sessions: SessionStore
    @ObservedObject var settings: SettingsStore
    @ObservedObject var controller: SessionController

    let onChange: () -> Void
    let onSave: () -> Void

    private var selectableDevices: [AudioDeviceInfo] {
        devices.selectableDevices
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            deviceList
            Divider()
            footer
        }
        .frame(minWidth: 620, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MultiAudio")
                        .font(.title2.weight(.semibold))
                    Text(statusText)
                        .foregroundStyle(statusColor)
                        .font(.callout)
                }

                Spacer()

                Button("Refresh") {
                    devices.refresh()
                    onChange()
                }

                Button(controller.isActive ? "Stop" : "Start") {
                    toggleSession()
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.isActive ? .red : .accentColor)
                .disabled(!controller.isActive && controller.selectedDeviceUIDs.count < 2)
            }

            HStack(spacing: 16) {
                Toggle("Drift correction", isOn: $settings.enableDriftCorrectionByDefault)
                Toggle("Restore output", isOn: $settings.restoreOutputOnStop)
                Spacer()
                Button("Save") { onSave() }
                    .disabled(controller.selectedDeviceUIDs.count < 2 || controller.isActive)
            }
            .font(.callout)
        }
        .padding(20)
    }

    private var deviceList: some View {
        Group {
            if selectableDevices.isEmpty {
                ContentUnavailableView(
                    "No Output Devices",
                    systemImage: "speaker.slash",
                    description: Text("Connect an output device or click Refresh.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(selectableDevices, id: \.uid) { device in
                            DeviceRow(
                                device: device,
                                isSelected: controller.isSelected(device.uid),
                                isSelectionLocked: controller.isActive,
                                onToggle: {
                                    controller.toggleSelection(device.uid)
                                    onChange()
                                },
                                onVolume: { value in
                                    controller.setVolume(
                                        forDeviceUID: device.uid,
                                        scalar: Float(value),
                                        refreshDevices: false
                                    )
                                    onChange()
                                },
                                onVolumeCommit: {
                                    devices.refresh()
                                    onChange()
                                }
                            )
                            Divider()
                                .padding(.leading, 56)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Label(devices.defaultOutputName, systemImage: "speaker.wave.2")
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            if !sessions.sessions.isEmpty {
                Menu("Sessions") {
                    ForEach(sessions.sessions) { session in
                        Button(session.name) {
                            start(session: session)
                        }
                        .disabled(!session.isValid)
                    }
                }
            }
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var statusText: String {
        if let error = controller.lastError {
            return error.localizedDescription
        }
        if controller.isActive {
            return controller.statusMessage
        }
        let count = controller.selectedDeviceUIDs.count
        if count == 0 {
            return "Select at least two output devices."
        }
        return "\(count) output\(count == 1 ? "" : "s") selected."
    }

    private var statusColor: Color {
        controller.lastError == nil ? .secondary : .red
    }

    private func toggleSession() {
        if controller.isActive {
            controller.stop()
        } else {
            controller.startQuickSession()
        }
        onChange()
    }

    private func start(session: AudioSession) {
        if controller.isActive {
            controller.stop()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            controller.start(session: session)
            onChange()
        }
    }
}

private struct DeviceRow: View {
    let device: AudioDeviceInfo
    let isSelected: Bool
    let isSelectionLocked: Bool
    let onToggle: () -> Void
    let onVolume: (Double) -> Void
    let onVolumeCommit: () -> Void

    init(
        device: AudioDeviceInfo,
        isSelected: Bool,
        isSelectionLocked: Bool,
        onToggle: @escaping () -> Void,
        onVolume: @escaping (Double) -> Void,
        onVolumeCommit: @escaping () -> Void
    ) {
        self.device = device
        self.isSelected = isSelected
        self.isSelectionLocked = isSelectionLocked
        self.onToggle = onToggle
        self.onVolume = onVolume
        self.onVolumeCommit = onVolumeCommit
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .disabled(isSelectionLocked)

            Image(systemName: device.sfSymbolName)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(device.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("\(device.transport.displayName) · \(Int(device.sampleRate)) Hz · \(device.channelCount) ch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 16)

            Slider(
                value: Binding(
                    get: { Double(device.volume ?? 1) },
                    set: { newValue in
                        onVolume(newValue)
                    }
                ),
                in: 0...1,
                onEditingChanged: { isEditing in
                    if !isEditing {
                        onVolumeCommit()
                    }
                }
            )
            .frame(width: 150)
            .disabled(device.volume == nil)

            Text(device.volume == nil ? "Fixed" : "\(Int(round((device.volume ?? 1) * 100)))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(device.volume == nil ? .secondary : .primary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
        .onTapGesture {
            guard !isSelectionLocked else { return }
            onToggle()
        }
    }
}
