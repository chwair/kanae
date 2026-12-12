//! gives the frameless qt window real frame styles on windows, so the shell treats it
//! like any other window: aero snap, restore when dragged while maximized, animations.

use std::sync::atomic::{AtomicIsize, Ordering};

use winapi::shared::minwindef::{BOOL, DWORD, LPARAM, LRESULT, TRUE, UINT, WPARAM};
use winapi::shared::windef::HWND;
use winapi::um::dwmapi::{DwmSetWindowAttribute, DWMNCRP_DISABLED, DWMWA_NCRENDERING_POLICY};
use winapi::um::processthreadsapi::GetCurrentThreadId;
use winapi::um::winuser::*;

const TITLE: &str = "Kanae";
const FRAME_STYLE: DWORD =
    WS_THICKFRAME | WS_CAPTION | WS_SYSMENU | WS_MAXIMIZEBOX | WS_MINIMIZEBOX;

/// the main window, 0 until `install` has found it.
static MAIN_HWND: AtomicIsize = AtomicIsize::new(0);
/// qt's own window procedure, called for everything not handled here.
static PREV_PROC: AtomicIsize = AtomicIsize::new(0);

/// find the main window on the calling (gui) thread and give it the frame styles.
/// must run after the qml engine has created the window.
pub fn install() {
    unsafe { EnumThreadWindows(GetCurrentThreadId(), Some(enum_proc), 0); }
}

/// window property that marks the main window, so a second instance can find it.
const MAIN_PROP: &str = "Kanae.Main";
/// WM_COPYDATA tags for a list of paths, nul separated utf-16: to open, or to
/// add after the ones already open.
const COPYDATA_OPEN: usize = 0x4b41_4e45;
const COPYDATA_APPEND: usize = 0x4b41_4e46;

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

/// when kanae is already running, send it `paths`, bring its window forward and
/// return true; the caller should then exit. the first instance keeps the named
/// mutex for its whole life, so only later ones see it as taken.
pub fn hand_off_to_running(paths: &[String]) -> bool {
    use winapi::shared::winerror::ERROR_ALREADY_EXISTS;
    use winapi::um::errhandlingapi::GetLastError;
    use winapi::um::synchapi::CreateMutexW;

    let name = wide("Local\\Kanae.Player.Instance");
    unsafe {
        let mutex = CreateMutexW(std::ptr::null_mut(), 0, name.as_ptr());
        if mutex.is_null() || GetLastError() != ERROR_ALREADY_EXISTS {
            return false;
        }
    }
    // the running instance may still be starting up, give its window a moment.
    // having to wait means it was started together with us, by one explorer
    // multi-selection, so our files go after its own.
    for attempt in 0..50 {
        if let Some(hwnd) = find_running_window() {
            unsafe { send_paths(hwnd, paths, attempt > 0) };
            return true;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    false
}

fn find_running_window() -> Option<HWND> {
    unsafe extern "system" fn check(hwnd: HWND, out: LPARAM) -> BOOL {
        let prop = wide(MAIN_PROP);
        if GetPropW(hwnd, prop.as_ptr()).is_null() {
            return TRUE;
        }
        *(out as *mut HWND) = hwnd;
        0
    }
    let mut found: HWND = std::ptr::null_mut();
    unsafe { EnumWindows(Some(check), &mut found as *mut HWND as LPARAM) };
    (!found.is_null()).then_some(found)
}

unsafe fn send_paths(hwnd: HWND, paths: &[String], append: bool) {
    if !paths.is_empty() {
        let data: Vec<u16> = paths.join("\0").encode_utf16().collect();
        let cds = COPYDATASTRUCT {
            dwData: if append { COPYDATA_APPEND } else { COPYDATA_OPEN },
            cbData: (data.len() * 2) as DWORD,
            lpData: data.as_ptr() as *mut _,
        };
        SendMessageTimeoutW(
            hwnd,
            WM_COPYDATA,
            0,
            &cds as *const COPYDATASTRUCT as LPARAM,
            SMTO_ABORTIFHUNG,
            3000,
            std::ptr::null_mut(),
        );
    }
    if IsIconic(hwnd) != 0 {
        ShowWindow(hwnd, SW_RESTORE);
    }
    SetForegroundWindow(hwnd);
}

/// maximize or restore through the system. qt only resizes a frameless window to the
/// work area, which the shell does not count as maximized (no restore on drag).
pub fn toggle_maximize() {
    let hwnd = MAIN_HWND.load(Ordering::Relaxed) as HWND;
    if hwnd.is_null() { return; }
    unsafe {
        let cmd = if IsZoomed(hwnd) != 0 { SC_RESTORE } else { SC_MAXIMIZE };
        PostMessageW(hwnd, WM_SYSCOMMAND, cmd, 0);
    }
}

unsafe extern "system" fn enum_proc(hwnd: HWND, _: LPARAM) -> BOOL {
    let mut buf = [0u16; 32];
    let n = GetWindowTextW(hwnd, buf.as_mut_ptr(), buf.len() as i32).max(0) as usize;
    if String::from_utf16_lossy(&buf[..n]) != TITLE {
        return TRUE;
    }
    // qml draws the whole window, so keep dwm from adding its own border and shadow.
    let policy: DWORD = DWMNCRP_DISABLED;
    DwmSetWindowAttribute(
        hwnd,
        DWMWA_NCRENDERING_POLICY,
        &policy as *const DWORD as *const _,
        std::mem::size_of::<DWORD>() as DWORD,
    );
    // nor its windows 11 border and corner rounding, which otherwise leave a light
    // pixel at the corners outside qml's own rounded edge.
    const DWMWA_WINDOW_CORNER_PREFERENCE: DWORD = 33;
    const DWMWA_BORDER_COLOR: DWORD = 34;
    let square: DWORD = 1; // DWMWCP_DONOTROUND
    let no_border: DWORD = 0xFFFF_FFFE; // DWMWA_COLOR_NONE
    for (attr, value) in [(DWMWA_WINDOW_CORNER_PREFERENCE, &square), (DWMWA_BORDER_COLOR, &no_border)] {
        DwmSetWindowAttribute(hwnd, attr, value as *const DWORD as *const _, std::mem::size_of::<DWORD>() as DWORD);
    }
    // subclass before restyling so the frame never gets a non-client area.
    PREV_PROC.store(SetWindowLongPtrW(hwnd, GWLP_WNDPROC, frame_proc as *const () as isize), Ordering::Relaxed);
    SetWindowLongPtrW(hwnd, GWL_STYLE, GetWindowLongPtrW(hwnd, GWL_STYLE) | FRAME_STYLE as isize);
    SetWindowPos(
        hwnd,
        std::ptr::null_mut(),
        0, 0, 0, 0,
        SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE,
    );
    let prop = wide(MAIN_PROP);
    SetPropW(hwnd, prop.as_ptr(), 1 as _);
    MAIN_HWND.store(hwnd as isize, Ordering::Relaxed);
    0
}

unsafe extern "system" fn frame_proc(hwnd: HWND, msg: UINT, wp: WPARAM, lp: LPARAM) -> LRESULT {
    let prev: WNDPROC = std::mem::transmute(PREV_PROC.load(Ordering::Relaxed));
    match msg {
        // no non-client area: the client rect stays the whole window, which is what qt
        // assumes for a frameless window. qml pads the maximized overhang itself.
        WM_NCCALCSIZE => 0,
        // nothing to paint there either.
        WM_NCPAINT => 0,
        // -1 stops the classic frame repaint on activation changes.
        WM_NCACTIVATE => CallWindowProcW(prev, hwnd, msg, wp, -1),
        // keep the frame styles if qt rewrites the window style later.
        WM_STYLECHANGING if wp as i32 == GWL_STYLE => {
            (*(lp as *mut STYLESTRUCT)).styleNew |= FRAME_STYLE;
            CallWindowProcW(prev, hwnd, msg, wp, lp)
        }
        // paths from a second instance, picked up by the qml side's poll.
        WM_COPYDATA if matches!((*(lp as *const COPYDATASTRUCT)).dwData, COPYDATA_OPEN | COPYDATA_APPEND) => {
            let cds = &*(lp as *const COPYDATASTRUCT);
            let data = std::slice::from_raw_parts(cds.lpData as *const u16, cds.cbData as usize / 2);
            let paths = String::from_utf16_lossy(data)
                .split('\0')
                .filter(|p| !p.is_empty())
                .map(str::to_string)
                .collect();
            crate::open_request::push(paths, cds.dwData == COPYDATA_APPEND);
            TRUE as LRESULT
        }
        _ => CallWindowProcW(prev, hwnd, msg, wp, lp),
    }
}
