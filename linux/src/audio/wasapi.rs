//! Short-lived, thread-local WASAPI access. Session detection never opens an
//! audio stream. Only a manually confirmed meeting can start output capture.
use crate::Result;
use std::{ptr, time::Instant};
use windows::{
    Win32::{
        Foundation::S_OK,
        Media::Audio::*,
        System::Com::{
            CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx,
            CoUninitialize,
        },
    },
    core::Interface,
};

const RATE: u32 = super::super::HZ as u32;
const UNAVAILABLE: &str =
    "Systemton ist nicht verfügbar. Prüfe die Standardausgabe oder nimm nur das Mikrofon auf.";
const INTERRUPTED: &str = "Die Standardausgabe wurde unterbrochen. Prüfe dein Audiogerät.";

// A COM apartment must end on the initializing thread after all of its objects.
struct Apartment(std::marker::PhantomData<*mut ()>);
impl Apartment {
    fn enter() -> windows::core::Result<Self> {
        // SAFETY: the worker is private to the recording or detection operation.
        unsafe { CoInitializeEx(None, COINIT_MULTITHREADED).ok()? };
        Ok(Self(std::marker::PhantomData))
    }

    fn devices(&self) -> windows::core::Result<IMMDeviceEnumerator> {
        // SAFETY: MMDeviceEnumerator is the system in-process device enumerator.
        unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_INPROC_SERVER) }
    }
}
impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: only constructed after a successful CoInitializeEx.
        unsafe { CoUninitialize() }
    }
}

pub fn active_capture(pid: u32) -> bool {
    matches!(capture_pid(pid, false), Ok(Some(_)))
}

pub fn capture_pid(pid: u32, browser: bool) -> windows::core::Result<Option<u32>> {
    if pid <= 1 || pid == std::process::id() {
        return Ok(None);
    }
    let com = Apartment::enter()?;
    // An inaccessible endpoint is not proof that the microphone is idle.
    // Keep searching, as another endpoint may still confirm the exact owner.
    let mut result = Ok(None);
    let mut unavailable = |error| result = Err(error);
    // SAFETY: all typed interfaces and out parameters stay on this worker.
    unsafe {
        let devices = com
            .devices()?
            .EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE)?;
        for n in 0..devices.GetCount()?.min(128) {
            let endpoint = devices.Item(n)?;
            let Ok(sessions) = endpoint
                .Activate::<IAudioSessionManager2>(CLSCTX_INPROC_SERVER, None)
                .and_then(|m| m.GetSessionEnumerator())
                .map_err(&mut unavailable)
            else {
                continue;
            };
            for i in 0..sessions.GetCount()?.min(256) {
                let Ok(session) = sessions.GetSession(i).map_err(&mut unavailable) else {
                    continue;
                };
                if !session
                    .GetState()
                    .map_err(&mut unavailable)
                    .is_ok_and(|s| s == AudioSessionStateActive)
                {
                    continue;
                }
                let Ok(s) = session
                    .cast::<IAudioSessionControl2>()
                    .map_err(&mut unavailable)
                else {
                    continue;
                };
                // GetProcessId can also return a non-error code for a shared session.
                // The high-level wrapper would discard that distinction. Accept only S_OK.
                let mut owner = 0;
                let status = (s.vtable().GetProcessId)(s.as_raw(), &mut owner);
                if let Err(error) = status.ok() {
                    unavailable(error);
                }
                if status == S_OK
                    && owner > 1
                    && (owner == pid || (browser && crate::desktop::browser_helper(pid, owner)))
                {
                    return Ok(Some(owner));
                }
            }
        }
    }
    result
}

/// The device is fixed for the entire meeting. No re-opening on default device changes.
pub(crate) struct Monitor {
    capture: IAudioCaptureClient,
    client: IAudioClient,
    _com: Apartment,
    started: Instant,
    frames: u64,
    stopped: bool,
}

impl Monitor {
    pub(super) fn open() -> Result<Self> {
        Self::connect().map_err(|_| UNAVAILABLE.into())
    }

    fn connect() -> windows::core::Result<Self> {
        let com = Apartment::enter()?;
        let format = WAVEFORMATEX {
            wFormatTag: WAVE_FORMAT_PCM as u16,
            nChannels: 1,
            nSamplesPerSec: RATE,
            nAvgBytesPerSec: RATE * 2,
            nBlockAlign: 2,
            wBitsPerSample: 16,
            cbSize: 0,
        };
        // SAFETY: shared loopback on a render endpoint. WASAPI either supplies
        // exactly the requested mono PCM or fails. No driver-specific casts.
        unsafe {
            let device = com
                .devices()?
                .GetDefaultAudioEndpoint(eRender, eMultimedia)?;
            let client = device.Activate::<IAudioClient>(CLSCTX_INPROC_SERVER, None)?;
            client.Initialize(
                AUDCLNT_SHAREMODE_SHARED,
                AUDCLNT_STREAMFLAGS_LOOPBACK
                    | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
                    | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                2_000_000,
                0,
                &format,
                None,
            )?;
            let capture = client.GetService::<IAudioCaptureClient>()?;
            client.Start()?;
            Ok(Self {
                capture,
                client,
                _com: com,
                started: Instant::now(),
                frames: 0,
                stopped: false,
            })
        }
    }

    pub(super) fn stop(&mut self) -> Result<()> {
        if !self.stopped {
            // SAFETY: there is no checked-out packet between reads.
            unsafe { self.client.Stop() }.map_err(|_| INTERRUPTED)?;
            self.stopped = true;
        }
        Ok(())
    }

    pub(super) fn read(&mut self, out: &mut [u8]) -> Result<Option<usize>> {
        // SAFETY: this is the only consumer of the shared stream. Never retain
        // a packet across a read or use its pointer after ReleaseBuffer.
        let available = unsafe { self.capture.GetNextPacketSize() }.map_err(|_| INTERRUPTED)?;
        if available == 0 {
            if self.stopped {
                return Ok(None);
            }
            // An idle endpoint can stop providing packets entirely. Keep the
            // timeline aligned to the mic, allowing a small packet scheduling lag.
            let due = silence_due(
                self.started.elapsed().as_millis() as u64,
                self.frames,
                out.len(),
            );
            out[..due].fill(0);
            self.frames += (due / 2) as u64;
            return Ok(Some(due));
        }
        let mut p = ptr::null_mut();
        let mut frames = 0;
        let mut flags = 0;
        // SAFETY: each nonempty buffer is consumed once and released in full,
        // including error cases. SILENT has no readable sample requirement.
        unsafe {
            self.capture
                .GetBuffer(&mut p, &mut frames, &mut flags, None, None)
                .map_err(|_| INTERRUPTED)?;
            if frames == 0 {
                return Ok(Some(0));
            }
            let n = frames as usize * 2;
            let silent = flags & AUDCLNT_BUFFERFLAGS_SILENT.0 as u32 != 0;
            let invalid = n > out.len() || (!silent && p.is_null());
            if !invalid {
                if silent {
                    out[..n].fill(0);
                } else {
                    out[..n].copy_from_slice(std::slice::from_raw_parts(p, n));
                }
            }
            self.capture
                .ReleaseBuffer(frames)
                .map_err(|_| INTERRUPTED)?;
            if invalid {
                return Err(INTERRUPTED.into());
            }
            self.frames += u64::from(frames);
            Ok(Some(n))
        }
    }
}

fn silence_due(elapsed_ms: u64, frames: u64, capacity: usize) -> usize {
    let expected = elapsed_ms
        .saturating_sub(60)
        .saturating_mul(u64::from(RATE))
        / 1000;
    expected.saturating_sub(frames).min((capacity / 2) as u64) as usize * 2
}

impl Drop for Monitor {
    fn drop(&mut self) {
        let _ = self.stop();
    }
}
