#if os(macOS)
import SwiftUI
import AppKit
import AxiomDocument

@main
struct AxiomApp: App {
    @NSApplicationDelegateAdaptor(AxiomApplicationDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup { (document: NativeWorkspaceDocument) in
            WorkspaceView(document: document)
        } makeDocument: { configuration, _ in
            NativeWorkspaceDocument(configuration: configuration)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            AxiomCommands()
        }

        Settings {
            AxiomSettingsView()
        }
        Window("关于 Axiom", id: "about") {
            AboutAxiomView()
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AxiomApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
#else
import Foundation
@main
enum AxiomUnsupportedPlatform {
    static func main() {
        FileHandle.standardError.write(Data("Axiom's graphical application requires macOS 27 on Apple Silicon. Use the axiom command-line product for supported headless operations.\n".utf8))
    }
}
#endif
