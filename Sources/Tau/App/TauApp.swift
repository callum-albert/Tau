import SwiftUI
import AppKit

@main
struct TauApp: App {
    @NSApplicationDelegateAdaptor(TauAppDelegate.self) var appDelegate
    @State private var store = TauStore()

    var body: some Scene {
        WindowGroup {
            TauRootView(store: store)
                .frame(minWidth: 900, minHeight: 600)
                .task {
                    await store.bootstrap()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新会话") {
                    store.startNewSession()
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("视图") {
                Button("切换侧边栏") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("停止生成") {
                    store.abortRun()
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }

        Settings {
            SettingsView(store: store)
        }
    }
}

@MainActor
final class TauAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct TauRootView: View {
    @Bindable var store: TauStore
    @AppStorage("tau.appearance") private var appearanceMode: String = "system"

    private var preferredColorScheme: ColorScheme? {
        switch appearanceMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if store.isSidebarVisible {
                SidebarView(store: store)
                    .transition(.move(edge: .leading))
                Divider()
            }

            MainCanvasView(store: store)
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(preferredColorScheme)
    }
}
