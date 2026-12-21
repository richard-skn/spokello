//! Embed Windows Explorer and Task Manager details in the GTK executable.
use std::{env, fs, io::ErrorKind, path::PathBuf, process::Command};

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if env::var("TARGET").as_deref() != Ok("x86_64-pc-windows-gnu") {
        return;
    }
    println!("cargo:rerun-if-changed=src/main.rs");
    println!("cargo:rerun-if-env-changed=WINDRES");
    println!("cargo:rerun-if-env-changed=SPOKELLO_ICON");
    let build: u16 = include_str!("src/main.rs")
        .lines()
        .find_map(|line| line.strip_prefix("const BUILD: u32 = "))
        .and_then(|value| value.strip_suffix(';')?.parse().ok())
        .expect("missing GTK build number");
    let version = env!("CARGO_PKG_VERSION");
    let numeric = format!(
        "{}.{}.{}.{build}",
        env!("CARGO_PKG_VERSION_MAJOR"),
        env!("CARGO_PKG_VERSION_MINOR"),
        env!("CARGO_PKG_VERSION_PATCH"),
    );
    let tuple = numeric.replace('.', ",");
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    let source = out.join("spokello.rc");
    let object = out.join("spokello-res.o");
    let mut resource = format!(
        r#"1 VERSIONINFO
FILEVERSION {tuple}
PRODUCTVERSION {tuple}
FILEOS 0x40004
FILETYPE 1
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904B0"
        BEGIN
            VALUE "ProductName", "Spokello\0"
            VALUE "ProductVersion", "{version}\0"
            VALUE "FileDescription", "Spokello\0"
            VALUE "FileVersion", "{numeric}\0"
            VALUE "OriginalFilename", "whisperless-gtk.exe\0"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x0409, 1200
    END
END
"#
    );
    // Declare awareness before the single-instance message window is created.
    fs::write(out.join("dpi.manifest"), r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2, PerMonitor</dpiAwareness>
    </windowsSettings>
  </application>
</assembly>"#).expect("cannot write DPI manifest");
    resource.push_str("1 24 \"dpi.manifest\"\n");
    if let Some(icon) = env::var_os("SPOKELLO_ICON").map(PathBuf::from) {
        assert!(icon.is_absolute() && icon.is_file() && !icon.is_symlink());
        println!("cargo:rerun-if-changed={}", icon.display());
        let data = fs::read(icon).expect("cannot read SPOKELLO_ICON");
        assert!(
            data.starts_with(&[0, 0, 1, 0, 7, 0]),
            "invalid Spokello ICO"
        );
        // Avoid quoting a host-specific path in the resource source.
        fs::write(out.join("Spokello.ico"), data).expect("cannot copy Spokello.ico");
        resource.push_str("1 ICON \"Spokello.ico\"\n");
    }
    fs::write(&source, resource).expect("cannot write Windows resources");
    let configured = env::var_os("WINDRES");
    for fallback in ["x86_64-w64-mingw32-windres", "windres"] {
        let tool = configured.as_deref().unwrap_or(fallback.as_ref());
        match Command::new(tool)
            .current_dir(&out)
            .args(["-J", "rc", "-O", "coff", "-F", "pe-x86-64", "-i"])
            .arg(&source)
            .arg("-o")
            .arg(&object)
            .status()
        {
            Err(e) if configured.is_none() && e.kind() == ErrorKind::NotFound => continue,
            Err(e) => panic!("cannot run {tool:?}: {e}"),
            Ok(status) => assert!(status.success(), "{tool:?} failed"),
        }
        println!(
            "cargo:rustc-link-arg-bin=whisperless-gtk={}",
            object.display()
        );
        return;
    }
    println!("cargo:warning=Set WINDRES for Windows file properties before packaging Spokello.");
}
