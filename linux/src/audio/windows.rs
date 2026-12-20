//! WinMM capture for Windows 10 and 11. The callback only signals completed
//! buffers; all copying, resampling and queue management run on the worker.
use crate::Result;
use std::{
    cell::UnsafeCell,
    ptr,
    sync::atomic::{AtomicBool, Ordering},
};
use windows_sys::Win32::{
    Media::{
        Audio::*,
        MM_WIM_DATA,
        Multimedia::{DRV_QUERYDEVICEINTERFACE, DRV_QUERYDEVICEINTERFACESIZE},
    },
    System::RemoteDesktop::*,
};
use zeroize::Zeroize;

pub(super) const SESSION: &str = "Die Windows-Sitzung ist gesperrt, getrennt oder nicht erkennbar.";
const MISSING: &str =
    "Das gewählte Mikrofon ist nicht verbunden. Wähle unter „Audio & Sprache“ ein anderes Gerät.";
const UNAVAILABLE: &str = "Mikrofon nicht verfügbar. Prüfe in Windows unter „Datenschutz und Sicherheit“ die Mikrofonfreigabe für Desktop-Apps.";
const FAILED: &str = "Die Aufnahme wurde unterbrochen. Prüfe das Eingabegerät.";

/// A recognised lock must also suspend a newly started app. An unavailable
/// WTS service can still permit offline library access, never audio or input.
pub(super) fn session() -> Result<Option<String>> {
    let mut data = ptr::null_mut();
    let mut bytes = 0;
    // SAFETY: WTS owns the returned record until WTSFreeMemory. Check its size
    // and version before accessing the tagged union. No usernames leave WTS.
    unsafe {
        if WTSQuerySessionInformationW(
            WTS_CURRENT_SERVER_HANDLE,
            WTS_CURRENT_SESSION,
            WTSSessionInfoEx,
            &mut data,
            &mut bytes,
        ) == 0
            || data.is_null()
        {
            return Err(SESSION.into());
        }
        let mut result = Err(SESSION.into());
        if bytes as usize >= size_of::<WTSINFOEXW>() {
            let record = &*data.cast::<WTSINFOEXW>();
            if record.Level == 1 {
                let info = &record.Data.WTSInfoExLevel1;
                if info.SessionState != WTSActive
                    || info.SessionFlags == WTS_SESSIONSTATE_LOCK as i32
                {
                    result = Ok(None);
                } else if info.SessionFlags == WTS_SESSIONSTATE_UNLOCK as i32 {
                    result = Ok(Some(format!("{}-{}", info.SessionId, info.LogonTime)));
                }
            }
        }
        WTSFreeMemory(data.cast());
        result
    }
}

fn wide_text(buf: &[u16]) -> Option<String> {
    let len = buf.iter().position(|&u| u == 0)?;
    String::from_utf16(&buf[..len])
        .ok()
        .filter(|s| !s.is_empty() && !s.contains(char::is_control))
}

fn device(index: u32) -> Option<(String, String)> {
    let mut caps = WAVEINCAPSW::default();
    let mut bytes = 0u32;
    let id = index as usize as HWAVEIN;
    // SAFETY: These two system-intercepted messages require a device ID in
    // place of a handle. Both lengths refer to bytes including the UTF-16 NUL.
    unsafe {
        if waveInGetDevCapsW(index as usize, &mut caps, size_of::<WAVEINCAPSW>() as u32) != 0
            || waveInMessage(
                id,
                DRV_QUERYDEVICEINTERFACESIZE,
                (&raw mut bytes) as usize,
                0,
            ) != 0
            || !(4..=8192).contains(&bytes)
            || !bytes.is_multiple_of(2)
        {
            return None;
        }
        let mut buffer = vec![0u16; bytes as usize / 2];
        if waveInMessage(
            id,
            DRV_QUERYDEVICEINTERFACE,
            buffer.as_mut_ptr() as usize,
            bytes as usize,
        ) != 0
        {
            return None;
        }
        // WAVEINCAPSW is packed. Copy before borrowing the UTF-16 array.
        let label = caps.szPname;
        Some((wide_text(&buffer)?, wide_text(&label)?))
    }
}

fn microphones() -> impl Iterator<Item = (u32, (String, String))> {
    // SAFETY: waveInGetNumDevs takes no pointers or handles.
    (0..unsafe { waveInGetNumDevs() }).filter_map(|i| device(i).map(|entry| (i, entry)))
}

pub fn devices() -> Result<Vec<(String, String)>> {
    Ok(microphones().map(|(_, device)| device).collect())
}

pub fn resolve_mic(input: &str) -> Result<(String, String)> {
    if !input.is_empty() {
        return microphones()
            .map(|(_, device)| device)
            .find(|(id, _)| id == input)
            .ok_or_else(|| MISSING.into());
    }
    let mut index = 0u32;
    let mut flags = 0u32;
    // SAFETY: this mapper message writes the preferred device index and status into two DWORDs.
    let ok = unsafe {
        waveInMessage(
            WAVE_MAPPER as usize as HWAVEIN,
            windows_sys::Win32::Media::Multimedia::DRVM_MAPPER_PREFERRED_GET,
            (&raw mut index) as usize,
            (&raw mut flags) as usize,
        )
    };
    if ok == 0
        && let Some(d) = device(index)
    {
        return Ok(d);
    }
    Err(tr!("Wähle unter „Audio & Sprache“ ein festes Mikrofon.").into())
}

#[path = "wasapi.rs"]
mod wasapi;
pub use wasapi::{active_capture, capture_pid};

pub(super) enum Prepared {
    Mic { index: u32, selected: String },
    Output,
}

pub(super) enum Stream {
    Mic(Microphone),
    Output(wasapi::Monitor),
}
impl Stream {
    pub(super) fn read(&mut self, buf: &mut [u8]) -> Result<Option<usize>> {
        match self {
            Self::Mic(m) => m.read(buf),
            Self::Output(m) => m.read(buf),
        }
    }
    pub(super) fn stop(&mut self) -> Result<()> {
        match self {
            Self::Mic(m) => m.stop(),
            Self::Output(m) => m.stop(),
        }
    }
}

impl Prepared {
    pub(super) fn new(input: &str, monitor: bool) -> Result<Self> {
        if monitor {
            return Ok(Self::Output);
        }
        let index = if input.is_empty() {
            WAVE_MAPPER
        } else {
            microphones()
                .find(|(_, (id, _))| id == input)
                .ok_or(MISSING)?
                .0
        };
        Ok(Self::Mic {
            index,
            selected: input.to_owned(),
        })
    }

    pub(super) fn open(self) -> Result<Stream> {
        let Self::Mic { index, selected } = self else {
            return wasapi::Monitor::open().map(Stream::Output);
        };
        let mut handle = ptr::null_mut();
        let mut rate = super::HZ as u32;
        loop {
            let format = WAVEFORMATEX {
                wFormatTag: WAVE_FORMAT_PCM as u16,
                nChannels: 1,
                nSamplesPerSec: rate,
                nAvgBytesPerSec: rate * 2,
                nBlockAlign: 2,
                wBitsPerSample: 16,
                cbSize: 0,
            };
            // SAFETY: format and handle live through the call. The static callback
            // never accesses any buffer until after it has been prepared and queued.
            let rc = unsafe {
                waveInOpen(
                    &mut handle,
                    index,
                    &format,
                    on_packet as *const () as usize,
                    0,
                    CALLBACK_FUNCTION,
                )
            };
            if rc == 0 {
                break;
            }
            if rc != WAVERR_BADFORMAT || rate == 48_000 {
                return Err(UNAVAILABLE.into());
            }
            rate = 48_000;
        }
        let mut stream = Microphone {
            handle,
            buffers: Box::new(std::array::from_fn(|_| Packet::default())),
            prepared: 0,
            next: 0,
            drained: 0,
            stopping: false,
            rate,
        };
        if index != WAVE_MAPPER && device(index).is_none_or(|(id, _)| id != selected) {
            return Err(MISSING.into());
        }
        for buffer in stream.buffers.iter() {
            let header = buffer.header.get();
            // SAFETY: Fixed heap addresses remain valid until reset/unprepare
            // in Drop, including the case of partially initialized recordings.
            unsafe {
                (*header).lpData = buffer.bytes.get().cast();
                (*header).dwBufferLength = rate * 2 / 25; // 40 ms
                (*header).dwUser = (&raw const buffer.done) as usize;
                if waveInPrepareHeader(handle, header, HEADER) != 0 {
                    return Err(UNAVAILABLE.into());
                }
                stream.prepared += 1;
                if waveInAddBuffer(handle, header, HEADER) != 0 {
                    return Err(UNAVAILABLE.into());
                }
            }
        }
        // SAFETY: The handle is open, all buffers prepared and queued.
        if unsafe { waveInStart(handle) } != 0 {
            return Err(UNAVAILABLE.into());
        }
        Ok(Stream::Mic(stream))
    }
}

const HEADER: u32 = size_of::<WAVEHDR>() as u32;
const N: usize = 10;
const CAP: usize = 48_000 * 2 / 25;

struct Packet {
    header: UnsafeCell<WAVEHDR>,
    bytes: UnsafeCell<[u8; CAP]>,
    done: AtomicBool,
}

impl Default for Packet {
    fn default() -> Self {
        Self {
            header: UnsafeCell::default(),
            bytes: UnsafeCell::new([0; CAP]),
            done: AtomicBool::new(false),
        }
    }
}

unsafe extern "system" fn on_packet(_: HWAVEIN, msg: u32, _: usize, param: usize, _: usize) {
    if msg == MM_WIM_DATA && param != 0 {
        // SAFETY: MM_WIM_DATA identifies exactly one prepared WAVEHDR returned
        // by WinMM. Its dwUser is our completion flag, stable until unprepare.
        let flag = unsafe { (*(param as *const WAVEHDR)).dwUser as *const AtomicBool };
        unsafe { (*flag).store(true, Ordering::Release) };
    }
}

pub(super) struct Microphone {
    handle: HWAVEIN,
    buffers: Box<[Packet; N]>,
    prepared: usize,
    next: usize,
    drained: usize,
    stopping: bool,
    rate: u32,
}

impl Microphone {
    fn stop(&mut self) -> Result<()> {
        // SAFETY: Reset stops input and returns the final partial buffer along
        // with all other queued buffers. Drain them without requeuing.
        if unsafe { waveInReset(self.handle) } != 0 {
            return Err(FAILED.into());
        }
        self.stopping = true;
        Ok(())
    }

    pub(super) fn read(&mut self, buf: &mut [u8]) -> Result<Option<usize>> {
        if self.drained == N {
            return Ok(None);
        }
        let packet = &self.buffers[self.next];
        if !packet.done.swap(false, Ordering::Acquire) {
            return Ok(Some(0));
        }
        let header = packet.header.get();
        // SAFETY: WinMM completed this packet. Only this worker may access its
        // contents until handing the header back with waveInAddBuffer.
        let count = unsafe {
            let n = (*header).dwBytesRecorded as usize;
            if n > (*header).dwBufferLength as usize
                || n > CAP
                || n > buf.len()
                || !n.is_multiple_of(2)
            {
                return Err(FAILED.into());
            }
            let data = &mut (&mut *packet.bytes.get())[..n];
            let count = copy_pcm(data, buf, self.rate);
            data.zeroize();
            (*header).dwBytesRecorded = 0;
            count
        };
        if self.stopping {
            self.drained += 1;
        } else if unsafe { waveInAddBuffer(self.handle, header, HEADER) } != 0 {
            return Err(FAILED.into());
        }
        self.next = (self.next + 1) % N;
        Ok(Some(count))
    }
}

fn copy_pcm(data: &[u8], output: &mut [u8], rate: u32) -> usize {
    if rate == 24_000 {
        output[..data.len()].copy_from_slice(data);
        return data.len();
    }
    // Some drivers accept only 48 kHz. Average adjacent samples before decimation.
    let (pairs, _) = data.as_chunks::<4>();
    for ([a, b, c, d], dst) in pairs.iter().zip(output.as_chunks_mut::<2>().0) {
        let sum = i32::from(i16::from_le_bytes([*a, *b])) + i32::from(i16::from_le_bytes([*c, *d]));
        *dst = ((sum / 2) as i16).to_le_bytes();
    }
    pairs.len() * 2
}

impl Drop for Microphone {
    fn drop(&mut self) {
        // SAFETY: No new queues can be submitted once Drop begins. Reset returns
        // outstanding buffers. Never release memory still owned by a failed driver.
        unsafe {
            waveInReset(self.handle);
            let mut released = true;
            for packet in self.buffers.iter().take(self.prepared) {
                if waveInUnprepareHeader(self.handle, packet.header.get(), HEADER) != 0 {
                    released = false;
                } else {
                    (*packet.bytes.get()).zeroize();
                }
            }
            waveInClose(self.handle);
            if !released {
                let pending = std::mem::replace(
                    &mut self.buffers,
                    Box::new(std::array::from_fn(|_| Packet::default())),
                );
                std::mem::forget(pending);
            }
        }
    }
}
