# SmartDiskCleaner 🧹🚀

<p align="center">
  <img src="references/smart_disk_cleaner_app_icon.png" alt="SmartDiskCleaner App Icon" width="128" height="128" style="border-radius: 26px;">
</p>

<p align="center">
  <strong>A transparent, safe, and developer-first disk space cleaner for macOS.</strong><br>
  Built with native Swift & SwiftUI. Zero telemetry. Zero login wiping. Non-destructive trashing.
</p>

<p align="center">
  <code>macOS 14.0+</code> • <code>Swift 5.9 / 6.0</code> • <code>Apple Silicon & Intel</code> • <code>GNU GPLv3 License</code>
</p>

---

## ⚡ Quick Install (Homebrew)

Install SmartDiskCleaner with a single command via Homebrew:

```bash
brew install --cask pgsamila/tap/smartdiskcleaner
```

To update in the future:
```bash
brew upgrade --cask smartdiskcleaner
```

---

## 💡 Why SmartDiskCleaner?

If you do modern software development on an Apple Silicon Mac (especially a **256GB M1/M2/M3** configuration), your SSD fills up alarmingly fast. A few Android emulator system images, nested Gradle daemons, Xcode `DerivedData`, abandoned simulators, and node package stores can quietly hoard **40 GB to 100 GB** of storage.

Commercial cleaners often:
1. Hide what they delete behind vague "System Junk" labels.
2. Accidentally wipe browser cookies and login sessions, forcing you to log into GitHub, Google, and your work tools all over again.
3. Charge expensive monthly subscriptions or run persistent background helper daemons.

**SmartDiskCleaner was built to solve this problem transparently.** It gives you a clean 3-step hierarchical tree view showing exact folder sizes, allows you to pick what to delete, and moves items safely to your macOS Bin instead of permanently wiping them.

---

## ✨ Key Features

- **🌲 3-Step Transparent Tree Workflow:**
  1. **Scan:** Asynchronously crawls caches across all developer environments and tools.
  2. **Select:** Interactive folder tree (`OutlineGroup`) with real-time selection calculation (`Selected: XX GB / Total: XX GB`).
  3. **Clean:** Deletes only user-authorized folders after explicit confirmation.
- **🛡️ Login & Profile Safe (Zero Session Wiping):**
  - Isolates volatile web cache (`~/Library/Caches/Google/Chrome/`) while strictly blacklisting profile directories (`~/Library/Application Support/Google/Chrome/`).
  - Never touches your cookies, saved passwords, bookmarks, WhatsApp desktop sessions, or Slack/Teams login tokens.
- **🗑️ Safe Trashing (Non-Destructive):**
  - Uses `FileManager.default.trashItem(at:resultingItemURL:)`. Every cleaned item is moved to your **macOS Bin**, allowing you to restore files if needed.
  - Zero raw `rm -rf` execution.
- **🧪 Built-in Dry-Run Safety:**
  - Includes a built-in Dry-Run mode (`#if DEBUG` or in-app toggle) for testing without altering disk state.
- **⚡ 100% Native & Lightweight:**
  - Written in pure Swift and SwiftUI. No Electron bloat, no analytics, no background telemetry daemons.

---

## 📸 Screenshots

| 1. Home / Quick Scan | 2. Real-Time Scanning |
| :---: | :---: |
| <img src="references/smart_disk_cleaner_home_screen.png" width="380" alt="Home Screen"> | <img src="references/screen2.png" width="380" alt="Scanning Screen"> |

| 3. Interactive Results Tree | 4. Summary & Space Recovered |
| :---: | :---: |
| <img src="references/smart_disk_cleaner_screen3_tree.png" width="380" alt="Results Tree"> | <img src="references/screen5.png" width="380" alt="Summary Screen"> |

---

## 🎯 What SmartDiskCleaner Cleans

### 📱 Mobile & Web Development
- **Xcode:** `DerivedData`, legacy `Archives`, device symbols (`iOS DeviceSupport`), and pruned unavailable simulator runtimes (`xcrun simctl delete unavailable`).
- **Android Studio & Gradle:** `~/.gradle/caches/`, `~/.gradle/daemon/`, and unused emulator `system-images`.
- **Package Managers:** Global caches for `npm` (`_cacache`), `yarn`, `pnpm-store`, `Homebrew` bottles, `CocoaPods`, and `Swift Package Manager`.
- **Flutter & Dart:** Stale `.pub-cache` archives and global compilation artifacts.

### 🎨 Creative Tools & Game Engines
- **Video & Audio:** Adobe Premiere Pro & After Effects media cache (`.cfa`, `.pek`, disk cache) and DaVinci Resolve `CacheClip` proxy renders.
- **Game Engines:** Unity global package cache, Unreal Engine Derived Data Cache (`DDC`), and Godot shader caches.
- **3D Modeling:** Blender physics simulation caches and swap files.

### 📦 Stale Downloads & Unused Applications
- **Downloads Audit:** Finds installers (`.dmg`, `.pkg`, `.iso`, `.zip`) older than 30/60/90 days in `~/Downloads`.
- **Unused Apps:** Queries CoreServices Spotlight metadata (`kMDItemLastUsedDate`) to identify applications you haven't opened in months.

---

## 🔒 Safety Whitelist & Boundaries

SmartDiskCleaner strictly enforces an internal blacklist to protect personal data:

| Target | What We Clean | What We NEVER Touch (Exclusion Whitelist) |
| :--- | :--- | :--- |
| **Google Chrome / Chromium** | `~/Library/Caches/Google/Chrome/` (HTTP & code cache) | `~/Library/Application Support/Google/Chrome/` (Cookies, Passwords, Logins, Profiles) |
| **Microsoft Teams** | `~/Library/Caches/com.microsoft.teams2` | `~/Library/Group Containers/UBF8T346G9.com.microsoft.teams` |
| **WhatsApp Desktop** | App cache containers | Crypto session databases and user message history |
| **Slack / Discord** | GPU and image caches | Local storage authentication tokens |
| **System** | Diagnostic crash logs > 14 days | User documents, Keychains, and source project files |

---

## 🛠️ Installation & Building

### Prerequisites
- macOS 14.0 (Sonoma) or macOS 15.0 (Sequoia)
- Xcode 15.0+ or Command Line Tools
- Apple Silicon (M1/M2/M3/M4) or Intel Mac

### Building from Source

1. Clone the repository:
   ```bash
   git clone git@github.com:pgsamila/SmartDiskCleaner.git
   cd SmartDiskCleaner
   ```

2. Open the project in Xcode:
   ```bash
   open SmartDiskCleaner.xcodeproj
   ```

3. Configure signing:
   - Select your target -> **Signing & Capabilities**.
   - Choose your personal development team.

4. Run (`Cmd + R`) or Build Archive (`Product > Archive`).

---

## 🔑 Permissions: Full Disk Access (FDA)

Because macOS restricts sandbox access to protect user directories, cleaning system caches and developer directories located in `~/Library` requires **Full Disk Access**:

1. Open **System Settings** on your Mac.
2. Navigate to **Privacy & Security** > **Full Disk Access**.
3. Toggle the switch next to **SmartDiskCleaner** (or click `+` and select the app from `/Applications`).

*Note: SmartDiskCleaner will gracefully catch permission errors and skip inaccessible folders if FDA is not granted.*

---

## 🗺️ Project Architecture

```
SmartDiskCleaner/
├── App/
│   ├── SmartDiskCleanerApp.swift      # Main entry point & window styling
│   └── AppConfig.swift                 # Global configs & Dry-Run safety flags
├── Models/
│   ├── CacheCategory.swift            # Groupings (Dev, Creative, System, Downloads)
│   ├── CacheNode.swift                # Tree model with hierarchical byte aggregation
│   └── ScanResult.swift               # Scan status & snapshot models
├── Services/
│   ├── DirectoryScanner.swift         # Async streaming filesystem crawler
│   ├── DiskCleanerEngine.swift        # Safe trashing via NSFileManager
│   ├── AppUsageAuditor.swift          # CoreServices kMDItemLastUsedDate queries
│   └── SystemPermissionManager.swift  # Full Disk Access status detection
├── ViewModels/
│   └── CleanerViewModel.swift         # Central observable state & progress manager
├── Views/
│   ├── MainContainerView.swift        # 6-screen navigation controller
│   ├── HomeScanView.swift             # Screen 1: Quick Scan & Manual Scan
│   ├── ScanningProgressView.swift     # Screen 2: Real-time path & progress ring
│   ├── ResultsTreeView.swift          # Screen 3: Expandable OutlineGroup & checkboxes
│   ├── CleaningExecutionView.swift    # Screen 4: Trashing progress & cancel trigger
│   ├── CleaningCompleteView.swift     # Screen 5: Summary of recovered gigabytes
│   └── AboutView.swift                # Screen 6: Open-source developer story
└── Components/
    ├── GlowingScanButton.swift        # Ambient glow button component
    └── DeleteConfirmationSheet.swift  # Modal review sheet before trashing
```

---

## 🤝 Contributing

Contributions are welcome! If there is a developer tool, language cache, or package manager you'd like to add:

1. Fork the Project.
2. Create your Feature Branch (`git checkout -b feature/AddBunCache`).
3. Add your path rule in `Models/CacheCategory.swift`.
4. Commit your changes (`git commit -m 'feat: add support for Bun cache directory'`).
5. Push to the Branch (`git push origin feature/AddBunCache`).
6. Open a Pull Request.

---

## 📄 License

Distributed under the **GNU GPLv3 License**. See `LICENSE` for more information.

---

## 💬 Acknowledgments

- Inspired by the open-source community and tools like **PureMac** and **MacSweep**.
- Crafted with care for Mac mini, MacBook Air, and MacBook Pro developers balancing performance on tight SSDs.
- Created by [@pgsamila](https://github.com/pgsamila).
