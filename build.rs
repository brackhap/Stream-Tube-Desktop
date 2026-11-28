fn main() {
    // macOS: let dyld find libmpv and bundled frameworks. Homebrew installs
    // under /opt/homebrew (Apple Silicon) or /usr/local (Intel); a packaged
    // .app keeps libmpv inside Contents/Frameworks next to the executable.
    #[cfg(target_os = "macos")]
    {
        println!("cargo:rustc-link-arg=-Wl,-rpath,/opt/homebrew/lib");
        println!("cargo:rustc-link-arg=-Wl,-rpath,/usr/local/lib");
        println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path/../Frameworks");
        println!("cargo:rustc-link-arg=-Wl,-rpath,@loader_path/../Frameworks");
        println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path/../lib");
        println!("cargo:rustc-link-arg=-Wl,-rpath,@loader_path/../lib");
    }
    // application icon (resource id 1 is what the window and taskbar use)
    #[cfg(windows)]
    {
        println!("cargo:rerun-if-changed=assets/streamtube.rc");
        println!("cargo:rerun-if-changed=assets/streamtube.ico");
        println!("cargo:rerun-if-changed=assets/accent");
        let _ = embed_resource::compile("assets/streamtube.rc", embed_resource::NONE);
    }
}
