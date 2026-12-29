use objc2::{msg_send, runtime::AnyObject};
use objc2_app_kit::{NSEvent, NSScreen, NSWindow, NSWindowCollectionBehavior};
use objc2_core_graphics::{CGWindowLevelForKey, CGWindowLevelKey};
use objc2_foundation::MainThreadMarker;
use winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use winit::window::{Window, WindowAttributes};

pub fn attributes(a: WindowAttributes, _: (i32, i32)) -> WindowAttributes {
    a
}

pub fn ready() -> bool {
    true
}

/// Under the icons, on every space, invisible to the mouse and to Mission Control.
pub fn attach(window: &Window) {
    let Ok(handle) = window.window_handle() else { return };
    let RawWindowHandle::AppKit(handle) = handle.as_raw() else { return };
    // SAFETY: winit keeps the view alive for as long as `window`, and this is the main thread.
    unsafe {
        let view: *mut AnyObject = handle.ns_view.as_ptr().cast();
        let window: *mut NSWindow = msg_send![view, window];
        let Some(window) = window.as_ref() else { return };
        window.setLevel(CGWindowLevelForKey(CGWindowLevelKey::DesktopWindowLevelKey) as isize);
        window.setIgnoresMouseEvents(true);
        window.setHasShadow(false);
        window.setCollectionBehavior(
            NSWindowCollectionBehavior::CanJoinAllSpaces
                | NSWindowCollectionBehavior::Stationary
                | NSWindowCollectionBehavior::IgnoresCycle,
        );
    }
}

/// Compiling a wallpaper leaves freed memory behind. Give it back to the system.
pub fn trim() {
    unsafe extern "C" {
        fn malloc_zone_pressure_relief(zone: *mut std::ffi::c_void, goal: usize) -> usize;
    }
    // SAFETY: a null zone means all of them, and 0 means as much as possible.
    unsafe { malloc_zone_pressure_relief(std::ptr::null_mut(), 0) };
}

/// Pointer in global physical pixels with a top-left origin, and the left button.
pub fn pointer(scale: f64) -> Option<((f64, f64), bool)> {
    let main = MainThreadMarker::new()?;
    // Cocoa measures up from the bottom of the first screen.
    let height = NSScreen::screens(main).firstObject()?.frame().size.height;
    let at = NSEvent::mouseLocation();
    Some(((at.x * scale, (height - at.y) * scale), NSEvent::pressedMouseButtons() & 1 == 1))
}

/// True when nothing but the desktop is under the pointer.
pub fn on_desktop() -> bool {
    use objc2_core_foundation::{CFDictionary, CFNumber, CFRetained, CFString, CFType};
    use objc2_core_graphics::{CGWindowListCopyWindowInfo, CGWindowListOption, kCGWindowLayer};
    let Some(main) = MainThreadMarker::new() else { return false };
    let at = NSEvent::mouseLocation();
    let number = NSWindow::windowNumberAtPoint_belowWindowWithWindowNumber(at, 0, main);
    if number <= 0 {
        return true;
    }
    let Some(list) = CGWindowListCopyWindowInfo(CGWindowListOption::OptionIncludingWindow, number as u32) else {
        return false;
    };
    // SAFETY: the list holds dictionaries with string keys, as documented by CGWindowList.
    unsafe {
        let list = list.cast_unchecked::<CFDictionary<CFString, CFType>>();
        let layer: Option<CFRetained<CFType>> = list.get(0).and_then(|w| w.get(kCGWindowLayer));
        layer.and_then(|l| l.downcast::<CFNumber>().ok()).and_then(|n| n.as_i64()).is_some_and(|n| n < 0)
    }
}

/// Occlusion events from the window server already cover this.
pub fn covered(_: &Window) -> bool {
    false
}

pub fn on_battery() -> bool {
    std::process::Command::new("/usr/bin/pmset")
        .args(["-g", "batt"])
        .output()
        .is_ok_and(|o| String::from_utf8_lossy(&o.stdout).contains("Battery Power"))
}
