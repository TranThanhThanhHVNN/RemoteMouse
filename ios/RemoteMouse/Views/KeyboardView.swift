import SwiftUI

struct KeyboardView: View {
    @EnvironmentObject private var connection: ConnectionManager
    @EnvironmentObject private var settings: AppSettings

    @State private var draftText: String = ""
    @State private var liveText: String = ""
    @State private var isLiveMode: Bool = false
    @State private var activeModifiers: Set<KeyModifier> = []
    @State private var showFunctionKeys: Bool = false
    @FocusState private var textFieldFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Text input card (Vietnamese Unicode safe)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Gõ văn bản (hỗ trợ tiếng Việt)", systemImage: "text.cursor")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Toggle("Gõ trực tiếp", isOn: $isLiveMode)
                            .labelsHidden()
                        Text("Live")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(isLiveMode ? .blue : .secondary)
                    }

                    if isLiveMode {
                        TextField("Chạm vào đây để gõ thẳng lên laptop…", text: $liveText)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($textFieldFocused)
                            .onChange(of: liveText) { newValue in
                                guard isLiveMode else { return }
                                if !newValue.isEmpty {
                                    connection.typeText(newValue)
                                    liveText = ""
                                }
                            }
                            .onSubmit {
                                connection.pressKey("enter")
                            }
                    } else {
                        TextEditor(text: $draftText)
                            .frame(minHeight: 84, maxHeight: 120)
                            .padding(6)
                            .background(Color.black.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
                            .focused($textFieldFocused)

                        HStack {
                            Button {
                                draftText = ""
                            } label: {
                                Text("Xoá ô")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .disabled(draftText.isEmpty)

                            Spacer()

                            Button {
                                guard !draftText.isEmpty else { return }
                                connection.typeText(draftText)
                                HapticsManager.click(enabled: settings.hapticsEnabled)
                                draftText = ""
                            } label: {
                                Label("Gửi văn bản", systemImage: "paperplane.fill")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(draftText.isEmpty || !connection.isConnected)
                        }
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Sticky modifier keys bar
                VStack(alignment: .leading, spacing: 8) {
                    Text("Phím tổ hợp (nhấn giữ nhiều phím)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.7))

                    HStack(spacing: 8) {
                        ForEach(KeyModifier.allCases) { mod in
                            let selected = activeModifiers.contains(mod)
                            Button {
                                HapticsManager.tick(enabled: settings.hapticsEnabled)
                                if selected {
                                    activeModifiers.remove(mod)
                                } else {
                                    activeModifiers.insert(mod)
                                }
                            } label: {
                                Text(mod.label)
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundColor(.white)
                                    .background(selected ? Color.blue : Color.white.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }

                // Core special keys
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    keyButton("Esc", key: "esc")
                    keyButton("Tab", key: "tab")
                    keyButton("⌫ Back", key: "backspace")
                    keyButton("Delete", key: "delete")
                    keyButton("Home", key: "home")
                    keyButton("End", key: "end")
                    keyButton("PgUp", key: "pgup")
                    keyButton("PgDn", key: "pgdn")
                    keyButton("Space", key: "space")
                    keyButton("Enter", key: "enter", tint: .blue)
                    keyButton("Win", key: "win")
                    keyButton("PrtSc", key: "printscreen")
                }

                // Arrow D-pad
                VStack(spacing: 8) {
                    keyButton("↑", key: "up")
                        .frame(width: 90)
                    HStack(spacing: 8) {
                        keyButton("←", key: "left")
                            .frame(width: 90)
                        keyButton("↓", key: "down")
                            .frame(width: 90)
                        keyButton("→", key: "right")
                            .frame(width: 90)
                    }
                }
                .padding(.vertical, 4)

                // Windows shortcut chips
                VStack(alignment: .leading, spacing: 8) {
                    Text("Phím tắt Windows nhanh")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.7))

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        comboButton("Ctrl + C", key: "c", mods: [.ctrl])
                        comboButton("Ctrl + V", key: "v", mods: [.ctrl])
                        comboButton("Ctrl + X", key: "x", mods: [.ctrl])
                        comboButton("Ctrl + Z", key: "z", mods: [.ctrl])
                        comboButton("Ctrl + A", key: "a", mods: [.ctrl])
                        comboButton("Ctrl + S", key: "s", mods: [.ctrl])
                        comboButton("Alt + Tab", key: "tab", mods: [.alt])
                        comboButton("Alt + F4", key: "f4", mods: [.alt])
                        comboButton("Win + D", key: "d", mods: [.win])
                        comboButton("Win + E", key: "e", mods: [.win])
                        comboButton("Win + L", key: "l", mods: [.win])
                        comboButton("Task Mgr", key: "esc", mods: [.ctrl, .shift])
                    }
                }

                // Function keys F1-F12 (collapsible)
                DisclosureGroup("Phím chức năng (F1 – F12)", isExpanded: $showFunctionKeys) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(1...12, id: \.self) { idx in
                            keyButton("F\(idx)", key: "f\(idx)")
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(12)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .tint(.white)
            }
            .padding(12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func keyButton(_ label: String, key: String, tint: Color = Color.white.opacity(0.09)) -> some View {
        Button {
            HapticsManager.tick(enabled: settings.hapticsEnabled)
            connection.pressKey(key, modifiers: Array(activeModifiers))
            activeModifiers.removeAll()
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(tint)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func comboButton(_ label: String, key: String, mods: [KeyModifier]) -> some View {
        Button {
            HapticsManager.click(enabled: settings.hapticsEnabled)
            connection.pressKey(key, modifiers: mods)
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Color.blue.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.blue.opacity(0.38), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}
