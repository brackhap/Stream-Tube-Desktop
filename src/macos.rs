//! macOS-specific integration: Homebrew PATH for GUI launches, native menu
//! bar, AppKit window plumbing, and keeping the display awake.
//!
//! Only built on cfg(target_os = "macos").
use std::ffi::OsString;
use std::path::Path;

/// Homebrew prefix: Apple Silicon uses /opt/homebrew, Intel /usr/local.
pub fn homebrew_prefix() -> &'static Path {
    Path::new(if cfg!(target_arch = "aarch64") {
        "/opt/homebrew"
    } else {
        "/usr/local"
    })
}

/// Apps launched from Finder/Dock inherit a minimal PATH
/// (/usr/bin:/bin:/usr/sbin:/sbin), not the user's shell PATH. Append Homebrew
/// and the usual local bins so spawned yt-dlp, ffmpeg, deno and node are found.
/// Returns None when nothing needs adding.
pub fn path_with_homebrew() -> Option<OsString> {
    let current = std::env::var_os("PATH").unwrap_or_default();
    let mut paths: Vec<std::path::PathBuf> = std::env::split_paths(&current)
        .filter(|d| !d.as_os_str().is_empty())
        .collect();
    let mut changed = false;
    for dir in [
        homebrew_prefix().join("bin"),
        Path::new("/usr/local/bin").to_path_buf(),
        Path::new("/opt/local/bin").to_path_buf(),
    ] {
        if !paths.contains(&dir) {
            // Homebrew first: a brewed tool beats an older /usr/local copy.
            if dir.starts_with("/opt/homebrew") {
                paths.insert(0, dir);
            } else {
                paths.push(dir);
            }
            changed = true;
        }
    }
    if !changed {
        return None;
    }
    std::env::join_paths(paths).ok()
}

// ───────────────────────── native menu bar ─────────────────────────

use gpui_kit::{
    AnyWindowHandle, App, KeyBinding, Menu, MenuItem, NoAction, OsAction, SystemMenuType,
};

gpui_kit::actions!(streamtube, [About, Settings, Quit]);

/// The main application menu, with the conventional Cmd shortcuts.
pub fn init_menu(main_window: AnyWindowHandle, cx: &mut App) {
    cx.on_action({
        let main_window = main_window;
        move |_: &About, cx| {
            let _ = main_window.update(cx, |_, window, cx| {
                crate::ui::app::navigate(crate::ui::app::Route::Settings, window, cx);
            });
        }
    });
    cx.on_action({
        let main_window = main_window;
        move |_: &Settings, cx| {
            let _ = main_window.update(cx, |_, window, cx| {
                crate::ui::app::navigate(crate::ui::app::Route::Settings, window, cx);
            });
        }
    });
    cx.on_action({
        let main_window = main_window;
        move |_: &Quit, cx| {
            let _ = main_window.update(cx, |_, window, cx| crate::save_window_bounds(window, cx));
            crate::flush_watch_history(cx);
            cx.quit();
        }
    });
    cx.bind_keys([
        KeyBinding::new("cmd-,", Settings, None),
        KeyBinding::new("cmd-q", Quit, None),
    ]);
    cx.set_menus([
        Menu::new("Stream Tube").items([
            MenuItem::action("About Stream Tube", About),
            MenuItem::separator(),
            MenuItem::action("Settings...", Settings),
            MenuItem::separator(),
            MenuItem::os_submenu("Services", SystemMenuType::Services),
            MenuItem::separator(),
            MenuItem::action("Quit Stream Tube", Quit),
        ]),
        Menu::new("File").items([]),
        Menu::new("Edit").items([
            MenuItem::os_action("Undo", NoAction, OsAction::Undo),
            MenuItem::os_action("Redo", NoAction, OsAction::Redo),
            MenuItem::separator(),
            MenuItem::os_action("Cut", NoAction, OsAction::Cut),
            MenuItem::os_action("Copy", NoAction, OsAction::Copy),
            MenuItem::os_action("Paste", NoAction, OsAction::Paste),
            MenuItem::os_action("Select All", NoAction, OsAction::SelectAll),
        ]),
        Menu::new("View").items([]),
        Menu::new("Window").items([]),
    ]);
}
