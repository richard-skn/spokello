//! The only paths passed to the package manager are fixed system paths and the
//! freshly verified package in the receiver's private staging directory.
use super::{BINARY, DPKG, Format, INVALID, MARKER, Manifest, PACMAN, RPM, Result};
use std::path::Path;

const QUERY: &str = "/usr/bin/dpkg-query";
const DEB: &str = "/usr/bin/dpkg-deb";
const DEB_INSTALLED: &str = "--showformat=${Package} ${Version} ${Architecture} ${Status}\\n";
// Allow only the reviewed transition from the final package named whisperless.
const DEB_FILE: &str =
    "--showformat=${Package} ${Version} ${Architecture}|${Replaces}|${Breaks}\\n";
const RPM_INFO: &str = "%{NAME} %{EPOCHNUM}:%{VERSION}-%{RELEASE} %{ARCH}\\n";
const RPM_FILE: &str = "%{NAME} %{EPOCHNUM}:%{VERSION}-%{RELEASE} %{ARCH}|[%{OBSOLETENAME} %{OBSOLETEFLAGS:depflags} %{OBSOLETEVERSION}]\\n";

fn exact(bytes: Vec<u8>, expected: &str) -> Result<()> {
    if bytes != expected.as_bytes() {
        return Err(INVALID);
    }
    Ok(())
}

fn installed(
    format: Format,
    version: &str,
    run: &mut impl FnMut(&str, &[&str]) -> Result<Vec<u8>>,
) -> Result<()> {
    let v = format.version(version);
    match format {
        Format::Arch => {
            exact(
                run(PACMAN, &["-Q", "spokello"])?,
                &format!("spokello {v}\n"),
            )?;
            for file in [BINARY, MARKER] {
                exact(run(PACMAN, &["-Qoq", file])?, "spokello\n")?;
            }
        }
        Format::Deb => {
            exact(
                run(QUERY, &["--show", DEB_INSTALLED, "spokello"])?,
                &format!("spokello {v} amd64 install ok installed\n"),
            )?;
            for file in [BINARY, MARKER] {
                exact(
                    run(QUERY, &["--search", file])?,
                    &format!("spokello: {file}\n"),
                )?;
            }
        }
        Format::Rpm => {
            let identity = format!("spokello 0:{v} x86_64\n");
            exact(
                run(RPM, &["-q", "--queryformat", RPM_INFO, "spokello"])?,
                &identity,
            )?;
            for file in [BINARY, MARKER] {
                exact(
                    run(RPM, &["-q", "--queryformat", RPM_INFO, "--file", file])?,
                    &identity,
                )?;
            }
        }
    }
    Ok(())
}

pub(super) fn install(
    format: Format,
    path: &Path,
    signed: &Manifest,
    mut run: impl FnMut(&str, &[&str]) -> Result<Vec<u8>>,
) -> Result<()> {
    signed.valid_now()?;
    let path = path.to_str().ok_or(INVALID)?;
    let new = format.version(&signed.version);
    installed(format, env!("CARGO_PKG_VERSION"), &mut run)?;
    match format {
        Format::Arch => {
            exact(run(PACMAN, &["-Qp", path])?, &format!("spokello {new}\n"))?;
            // Pacman can add missing dependencies. Refuse any transaction other than
            // the one expected package, with exactly the signed version and architecture.
            exact(
                run(PACMAN, &["-Up", "--print-format", "%n %v %a", path])?,
                &format!("spokello {new} x86_64\n"),
            )?;
            signed.valid_now()?;
            run(PACMAN, &["-U", "--noconfirm", "--needed", path])?;
        }
        Format::Deb => {
            exact(
                run(DEB, &["--show", DEB_FILE, path])?,
                &format!("spokello {new} amd64|whisperless (<= 0.1.1-1)|\n"),
            )?;
            run(
                DPKG,
                &[
                    "--no-act",
                    "--refuse-downgrade",
                    "--skip-same-version",
                    "--install",
                    path,
                ],
            )?;
            signed.valid_now()?;
            run(
                DPKG,
                &[
                    "--refuse-downgrade",
                    "--skip-same-version",
                    "--install",
                    path,
                ],
            )?;
        }
        Format::Rpm => {
            exact(
                run(
                    RPM,
                    &[
                        "-q",
                        "--nomanifest",
                        "--queryformat",
                        RPM_FILE,
                        "--package",
                        path,
                    ],
                )?,
                &format!("spokello 0:{new} x86_64|whisperless <= 0.1.1-1\n"),
            )?;
            run(RPM, &["--test", "--freshen", path])?;
            signed.valid_now()?;
            run(RPM, &["--freshen", path])?;
        }
    }
    installed(format, &signed.version, &mut run)
}
