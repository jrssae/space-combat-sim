// The game's last resort when the engine's own shutdown would never finish (`AppQuit`).
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

/// Ends the process with no engine shutdown, no exit handlers and no waiting for other threads.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsProcessExit {
    base: Base<RefCounted>,
}

#[godot_api]
impl ScsProcessExit {
    #[func]
    fn exit_now(&self, code: i32) {
        end_process(code);
    }

    /// Ends the process `seconds` from now if it is still there by then. An engine that shuts down in time takes this with it.
    /// A wait that is not a finite number (NaN, infinity) sets no backstop rather than ending the process at once.
    #[func]
    fn exit_after(&self, seconds: f64, code: i32) {
        if !seconds.is_finite() {
            return;
        }
        let wait = std::time::Duration::from_secs_f64(seconds.max(0.0));
        std::thread::spawn(move || {
            std::thread::sleep(wait);
            end_process(code);
        });
    }
}

#[cfg(unix)]
fn end_process(code: i32) {
    unsafe extern "C" {
        fn fflush(stream: *mut std::ffi::c_void) -> i32;
        fn _exit(code: i32) -> !;
    }
    // SAFETY: both are the C library's; null flushes every open stream, so the log keeps its last lines.
    unsafe {
        fflush(std::ptr::null_mut());
        _exit(code)
    }
}

#[cfg(windows)]
fn end_process(code: i32) {
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn TerminateProcess(process: *mut std::ffi::c_void, code: u32) -> i32;
    }
    // SAFETY: the pseudo handle is always valid, and ending our own process needs no rights.
    unsafe {
        TerminateProcess(GetCurrentProcess(), code as u32);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    const CHILD: &str = "SCS_PROCESS_EXIT_CHILD";

    /// The end of a process is seen from outside it: this test runs itself again as the process that ends.
    #[test]
    fn the_process_ends_with_the_code_it_was_given() {
        if std::env::var_os(CHILD).is_some() {
            end_process(7);
        }
        let this = std::env::current_exe().expect("the test's own path");
        let status = Command::new(this)
            .args([
                "--exact",
                "process_exit::tests::the_process_ends_with_the_code_it_was_given",
            ])
            .env(CHILD, "1")
            .status()
            .expect("the child starts");
        assert_eq!(status.code(), Some(7));
    }
}
