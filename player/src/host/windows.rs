use std::ptr::{null, null_mut};
use windows_sys::Win32::{
    Foundation::{HWND, LPARAM, POINT, RECT},
    Graphics::Gdi::{GetMonitorInfoW, MONITOR_DEFAULTTONEAREST, MONITORINFO, MapWindowPoints, MonitorFromWindow},
    System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS},
    UI::{Input::KeyboardAndMouse::{GetAsyncKeyState, VK_LBUTTON}, WindowsAndMessaging::*},
};
use winit::platform::windows::WindowAttributesExtWindows;
use winit::raw_window_handle::{HasWindowHandle, RawWindowHandle, Win32WindowHandle};
use winit::window::{Window, WindowAttributes};

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}

/// Born as a child of the desktop layer, because winit puts back the window style it
/// knows whenever it shows a window.
pub fn attributes(a: WindowAttributes, position: (i32, i32)) -> WindowAttributes {
    let parent = layer();
    let mut at = POINT { x: position.0, y: position.1 };
    unsafe { MapWindowPoints(null_mut(), parent, &mut at, 1) };
    let a = a.with_skip_taskbar(true).with_position(winit::dpi::PhysicalPosition::new(at.x, at.y));
    match std::num::NonZeroIsize::new(parent as isize) {
        // SAFETY: a window of Explorer. If it goes away, ours is destroyed with it and the player opens another.
        Some(parent) => unsafe { a.with_parent_window(Some(RawWindowHandle::Win32(Win32WindowHandle::new(parent)))) },
        None => a,
    }
}

/// False while Explorer restarts and there is no desktop to draw on.
/// The Windows heap gives freed memory back by itself.
pub fn trim() {}

pub fn ready() -> bool {
    unsafe { !FindWindowW(wide("Progman").as_ptr(), null()).is_null() }
}

fn hwnd(window: &Window) -> Option<HWND> {
    match window.window_handle().ok()?.as_raw() {
        RawWindowHandle::Win32(h) => Some(h.hwnd.get() as HWND),
        _ => None,
    }
}

/// Explorer draws the icons in SHELLDLL_DefView. The layer right behind it is
/// where a wallpaper belongs; message 0x052C asks Explorer to create it.
fn layer() -> HWND {
    unsafe extern "system" fn find(top: HWND, out: LPARAM) -> i32 {
        unsafe {
            if !FindWindowExW(top, null_mut(), wide("SHELLDLL_DefView").as_ptr(), null()).is_null() {
                *(out as *mut HWND) = FindWindowExW(null_mut(), top, wide("WorkerW").as_ptr(), null());
            }
        }
        1
    }
    unsafe {
        let progman = FindWindowW(wide("Progman").as_ptr(), null());
        SendMessageTimeoutW(progman, 0x052C, 0xD, 1, SMTO_NORMAL, 1000, null_mut());
        // Windows 11 24H2 and later keep the layer inside Progman.
        let inside = FindWindowExW(progman, null_mut(), wide("WorkerW").as_ptr(), null());
        if !inside.is_null() {
            return inside;
        }
        let mut worker: HWND = null_mut();
        EnumWindows(Some(find), &mut worker as *mut HWND as LPARAM);
        if worker.is_null() { progman } else { worker }
    }
}

pub fn attach(window: &Window) {
    let Some(hwnd) = hwnd(window) else { return };
    unsafe { SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE) };
}

pub fn pointer(_scale: f64) -> Option<((f64, f64), bool)> {
    unsafe {
        let mut p = POINT { x: 0, y: 0 };
        (GetCursorPos(&mut p) != 0)
            .then(|| ((p.x as f64, p.y as f64), GetAsyncKeyState(VK_LBUTTON as i32) < 0))
    }
}

pub fn on_desktop() -> bool {
    unsafe {
        let mut p = POINT { x: 0, y: 0 };
        GetCursorPos(&mut p);
        let mut name = [0u16; 32];
        let n = GetClassNameW(WindowFromPoint(p), name.as_mut_ptr(), 32) as usize;
        let name = String::from_utf16_lossy(&name[..n]);
        ["SysListView32", "SHELLDLL_DefView", "WorkerW", "Progman"].contains(&name.as_str())
    }
}

/// A maximised or full-screen window on the same monitor hides the desktop.
pub fn covered(window: &Window) -> bool {
    let Some(hwnd) = hwnd(window) else { return false };
    unsafe {
        let front = GetForegroundWindow();
        if front.is_null() || front == GetShellWindow() || on_desktop_class(front) {
            return false;
        }
        let monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        if MonitorFromWindow(front, MONITOR_DEFAULTTONEAREST) != monitor {
            return false;
        }
        if IsZoomed(front) != 0 {
            return true;
        }
        let mut info: MONITORINFO = std::mem::zeroed();
        info.cbSize = size_of::<MONITORINFO>() as u32;
        let mut r: RECT = std::mem::zeroed();
        GetMonitorInfoW(monitor, &mut info);
        GetWindowRect(front, &mut r);
        let m = info.rcMonitor;
        r.left <= m.left && r.top <= m.top && r.right >= m.right && r.bottom >= m.bottom
    }
}

fn on_desktop_class(hwnd: HWND) -> bool {
    let mut name = [0u16; 32];
    let n = unsafe { GetClassNameW(hwnd, name.as_mut_ptr(), 32) } as usize;
    ["WorkerW", "Progman"].contains(&String::from_utf16_lossy(&name[..n]).as_str())
}

pub fn on_battery() -> bool {
    unsafe {
        let mut s: SYSTEM_POWER_STATUS = std::mem::zeroed();
        GetSystemPowerStatus(&mut s) != 0 && s.ACLineStatus == 0
    }
}
