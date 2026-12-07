# macOS Port - Plan & Implementation Notes

Fork of **Stream Tube** (Rust + GPUI, libmpv) ported to **macOS (Apple Silicon + Intel)**.

Status: tracks upstream **v1.0.6** (desktop 1.0.6 / Android 1.2.2). Adds the
configurable speed step + Shift+wheel speed control inspired by
[youtube-speed-control](https://github.com/Toxblh/youtube-speed-control), plus
Morocco (`MA`) in the region list.

The upstream code at 1.0.2 already compiled on macOS (cargo check); GPUI ships a native
AppKit + Metal backend, the mpv binding is software-rendering and already had a
cfg(target_os = "macos") branch, and there was a objc2 macOS dependency. The port therefore
focused on **(a) runtime correctness on macOS**, **(b) native macOS system integration**,
and **(c) macOS packaging**. Cargo.toml already had a
[target.'cfg(target_os = "macos")'.dependencies] block.

## Baseline finding

cargo check on aarch64-apple-darwin passed before any changes. The gaps were runtime, not
compilation. Prior art: upstream community/macos-apple-silicon branch (studied, not merged).

## Action plan (as ordered before building)

0. **Fork** the repo to a new folder, branch macos-port, verify baseline.
1. **Core runtime correctness**
   - links::process_alive: macOS has no /proc; use kill(pid, 0).
   - libmpv discovery: bundled .app/Contents/Frameworks, beside exe, @executable_path/../lib,
     Homebrew /opt/homebrew/lib, /usr/local/lib, MacPorts /opt/local/lib, /usr/lib,
     bare libmpv.2.dylib / libmpv.dylib; rpath in build.rs.
   - PATH augmentation for Finder-launched apps (macos::path_with_homebrew).
2. **macOS system integration**
   - Native menu bar (macos::init_menu): app menu + Edit + Window, Cmd+, , Cmd+Q.
   - Native traffic-lights; suppress custom min/max/close; left inset; transparent titlebar.
   - Keyboard accel parity: Cmd (m.platform) in addition to Ctrl.
   - Keep display awake while playing: NSProcessInfo beginActivityWithOptions idle-inhibit.
   - App icon: bundled .icns + runtime NSApplication.setApplicationIconImage.
   - Now Playing / media keys: MPNowPlayingInfoCenter + MPRemoteCommandCenter (src/now_playing.rs)
     on the shared src/media_session.rs.
   - Reveal in Finder (open -R); streamtube:// URL scheme via Info.plist.
   - Browser sign-in: find Chromium .app bundles; --use-mock-keychain.
   - Data dir ~/Library/Application Support/StreamTube.
3. **Tool fetching** - yt-dlp yt-dlp_macos; no upstream macOS FFmpeg -> Homebrew; ffmpeg_path searches Homebrew.
4. **Packaging** - packaging/macos/{Info.plist,streamtube.entitlements},
   scripts/package-macos.sh (.app, .icns, libmpv + dylibbundler, codesign, optional .dmg),
   .github/workflows/macos.yml, rpath in build.rs, embed-resource moved to Windows target.
5. **Verify** - cargo fmt, cargo check, cargo test, cargo build --release, package + ad-hoc sign + launch smoke test.

## Build on macOS

```sh
brew install mpv                 # libmpv.2.dylib
brew install ffmpeg yt-dlp       # optional: downloads + higher quality
rustup target add aarch64-apple-darwin x86_64-apple-darwin   # as needed

cargo build --release
cargo test                       # unit tests (network tests are #[ignore]d)

scripts/package-macos.sh --dmg   # -> dist/StreamTube.app + DMG, ad-hoc signed
```

## Platform audit (cfg sites)

Every cfg(windows) / cfg(target_os = "linux") site was checked for a macOS branch:

- **Windows-only, correctly excluded**: media_controls (SMTC), tray, Win32 icon/shortcut code,
  select_in_explorer, preload_vulkan_loader, embed-resource, windows_subsystem, hide_window, CRT-static.
- **Linux-only, correctly excluded**: mpris over D-Bus, Wayland idle-inhibit + X11 fallback (display.rs),
  topbar_drag, gpui-pre-windows / xim-ctext patches. On macOS idle_inhibit uses NSProcessInfo instead;
  media_session is shared; display::choose is a no-op.
- **macOS-specific**: process_alive, libmpv candidates + rpath, path_with_homebrew, menu bar, window chrome,
  idle-inhibit, app icon, Now Playing, Finder reveal, browser .app discovery, --use-mock-keychain, yt-dlp asset,
  FFmpeg-via-Homebrew, updater asset matching, rpath.
- **Cross-platform-already**: hide_pointer_until_moved (NSCursor), window.modifiers().secondary() (Cmd on macOS),
  dirs data dir, unix permissions (0700/0600), bundled QuickJS + Deno/Node search (/opt/homebrew/bin first),
  mpv hwdec=auto-copy (VideoToolbox on macOS), open::that.

## Notable behavior notes

- mpv is **dynamically loaded**; the app starts without libmpv and shows a "Could not start the video engine"
  message. For development, brew install mpv (or bundle it in .app/Contents/Frameworks).
- **Ad-hoc signing** is used by package-macos.sh; distribution needs a Developer ID + notarization
  (xcrun notarytool submit, then spctl verify). Ad-hoc builds trigger Gatekeeper warnings.
- **Entitlements** (JIT for the bundled QuickJS, unsigned executable memory, no library validation,
  network client/server for the local stream proxy + LAN Cast, AppleEvents for opening browsers).
- In-app **auto-update** on macOS is not wired to install; it offers the release page (Windows-only installer).
- **Tray / minimize-to-tray** is Windows-only; macOS uses normal window minimize + Cmd+Q.

## Known follow-ups (not blockers)

- Full **Developer-ID notarization** in CI (needs secrets).
- Ship **ffmpeg** bundled for macOS once an upstream macOS asset exists (currently Homebrew / PATH).
- Optional **Homebrew cask** formula.
- Windows/Linux unaffected; all macOS code is cfg(target_os = "macos").
