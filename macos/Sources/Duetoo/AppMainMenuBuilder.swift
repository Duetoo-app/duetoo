import AppKit
import DuetooCore

/// Builds native macOS top menu bar items (`Duetoo`, `Resolution`, `Sound`, `Window`)
/// shown whenever Duetoo switches to `.regular` activation policy (Control Center
/// or Reverse Cast window visible).
enum AppMainMenuBuilder {
    static func install(target: AnyObject) {
        let mainMenu = NSMenu()
        mainMenu.addItem(makeAppMenuItem(target: target))
        mainMenu.addItem(makeResolutionMenuItem(target: target))
        mainMenu.addItem(makeSoundMenuItem())
        mainMenu.addItem(makeWindowMenuItem(target: target))
        NSApp.mainMenu = mainMenu
    }

    private static func makeAppMenuItem(target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Duetoo")
        let about = NSMenuItem(
            title: "About Duetoo",
            action: #selector(AppDelegate.showAboutFromMenu),
            keyEquivalent: ""
        )
        about.target = target
        menu.addItem(about)
        menu.addItem(.separator())

        let center = NSMenuItem(
            title: "Control Center",
            action: #selector(AppDelegate.openControlCenter),
            keyEquivalent: ","
        )
        center.target = target
        menu.addItem(center)
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit Duetoo",
            action: #selector(AppDelegate.quitFromMenu),
            keyEquivalent: "q"
        )
        quit.target = target
        menu.addItem(quit)

        item.submenu = menu
        return item
    }

    private static func makeResolutionMenuItem(target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem(title: "Resolution", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Resolution")

        for preset in QualityPreset.allCases {
            let title: String
            switch preset {
            case .energy: title = "Energy Saver (30 FPS)"
            case .balanced: title = "Balanced (60 FPS)"
            case .sharp: title = "Sharp / HiDPI (60 FPS)"
            }
            let entry = NSMenuItem(
                title: title,
                action: #selector(AppDelegate.selectQualityPresetFromMenu(_:)),
                keyEquivalent: ""
            )
            entry.target = target
            entry.representedObject = preset.rawValue
            menu.addItem(entry)
        }
        menu.addItem(.separator())

        let fit = NSMenuItem(
            title: "Fit to Screen",
            action: #selector(AppDelegate.fitActiveCastWindow),
            keyEquivalent: "0"
        )
        fit.target = target
        menu.addItem(fit)

        item.submenu = menu
        return item
    }

    private static func makeSoundMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Sound", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Sound")
        let note = NSMenuItem(
            title: "Phone Audio Forwarding (Coming Soon)",
            action: nil,
            keyEquivalent: ""
        )
        note.isEnabled = false
        menu.addItem(note)
        item.submenu = menu
        return item
    }

    private static func makeWindowMenuItem(target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Window")
        menu.addItem(
            NSMenuItem(
                title: "Minimize",
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Zoom",
                action: #selector(NSWindow.performZoom(_:)),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Close Window",
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )
        menu.addItem(.separator())
        let pin = NSMenuItem(
            title: "Toggle Always on Top",
            action: #selector(AppDelegate.toggleActiveCastWindowPin),
            keyEquivalent: "p"
        )
        pin.keyEquivalentModifierMask = [.command, .shift]
        pin.target = target
        menu.addItem(pin)

        let rotate = NSMenuItem(
            title: "Rotate / Fit View",
            action: #selector(AppDelegate.rotateActiveCastWindow),
            keyEquivalent: "r"
        )
        rotate.target = target
        menu.addItem(rotate)

        item.submenu = menu
        NSApp.windowsMenu = menu
        return item
    }
}
