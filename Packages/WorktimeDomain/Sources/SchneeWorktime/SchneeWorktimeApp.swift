#if os(macOS)
    import SwiftUI
    import WorktimeApplication

    @main
    @MainActor
    struct SchneeWorktimeApp: App {
        @StateObject private var model = DesktopModel()
        @StateObject private var panel = WorktimePanelCoordinator()
        @Environment(\.openWindow) private var openWindow
        @AppStorage("worktimeAppearance") private var appearance = "system"
        @AppStorage("worktimeMenuDisplay") private var menuDisplay = MenuDisplayMode.countdown.rawValue

        var body: some Scene {
            MenuBarExtra {
                VStack(spacing: 0) {
                    panelControls
                    Button("勤務管理ウィンドウを開く") { openWindow(id: "worktime-management") }
                        .padding(8)
                    Divider()
                    WorktimeMenu(model: model)
                }
                .preferredColorScheme(WorktimeAppearance.colorScheme(appearance))
            } label: {
                if MenuDisplayMode(storedValue: menuDisplay) == .iconOnly {
                    Image(systemName: "clock")
                        .accessibilityLabel("SchneeWorktime：\(menuTitle)")
                } else {
                    Label(menuTitle, systemImage: "clock")
                        .monospacedDigit()
                }
            }
            .menuBarExtraStyle(.window)

            Window("勤務管理", id: "worktime-management") {
                WorktimeManagementWindow(model: model)
                    .preferredColorScheme(WorktimeAppearance.colorScheme(appearance))
            }
            .defaultSize(width: 760, height: 660)
        }

        private var panelControls: some View {
            HStack {
                Button(panel.visible ? "パネルを隠す" : "パネルを表示") {
                    panel.toggle(model: model)
                }
                Menu("表示設定") {
                    Button(panel.alwaysOnTop ? "最前面を解除" : "最前面にする") {
                        panel.toggleAlwaysOnTop()
                    }
                    Menu("パネルの情報量") {
                        ForEach(PanelDisplayMode.allCases, id: \.rawValue) { mode in
                            Button(mode.title + (panel.displayMode == mode ? " (選択中)" : "")) {
                                panel.setDisplayMode(mode)
                            }
                        }
                    }
                    Menu("不透明度") {
                        ForEach(PanelOpacity.allCases, id: \.rawValue) { value in
                            Button(value.title + (panel.opacity == value ? " (選択中)" : "")) {
                                panel.setOpacity(value)
                            }
                        }
                    }
                    Picker("メニューバー", selection: $menuDisplay) {
                        ForEach(MenuDisplayMode.allCases, id: \.rawValue) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    Picker("外観", selection: $appearance) {
                        Text("システム").tag("system")
                        Text("ライト").tag("light")
                        Text("ダーク").tag("dark")
                    }
                    Button("表示位置をリセット") { panel.resetPosition() }
                }
            }
            .padding(8)
        }

        private var menuTitle: String {
            if let glance = model.schemaTwoWorkGlance {
                if WorktimeDisplayDay.isPreviousEndedDay(glance.day, now: Date()) {
                    return "勤務開始前"
                }
                return MenuDisplayMode(storedValue: menuDisplay).label(glance)
            }
            guard model.ready, let glance = model.glance else { return "SchneeWorktime" }
            return MenuDisplayMode(storedValue: menuDisplay).label(glance)
        }
    }
#else
    import Foundation

    @main
    enum SchneeWorktimeApp {
        static func main() {
            FileHandle.standardError.write(Data("SchneeWorktime requires macOS 15 or later.\n".utf8))
        }
    }
#endif
