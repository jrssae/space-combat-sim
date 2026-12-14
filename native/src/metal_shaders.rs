// The first launch on a Mac, made shorter: Godot's Metal driver compiles every variant of every shader as soon as it is made,
// most of them never drawn. Its "lazy" mode compiles a variant when a pipeline first needs it, which is several times less work
// on an empty shader cache.
//
// That mode has a bug (Godot 4.8): the vertex and the fragment stage share one `MTLCompileOptions`, read only when the compile
// starts, so the vertex stage loses its "preserve invariance" flag. The depth pass and the color pass then disagree about where
// a surface is, and it shows holes. The flag only affects vertex positions marked invariant, so keeping it on for every stage
// is safe, and that is what the replaced setter does.
//
// macOS only, and only before the renderer starts. `GODOT_MTL_SHADER_LOAD_STRATEGY` set by hand wins (any value but "lazy" is
// Godot's own default, for comparing).
use std::ffi::{CStr, c_char, c_void};
use std::sync::OnceLock;

const STRATEGY: &str = "GODOT_MTL_SHADER_LOAD_STRATEGY";
const SETTER: &CStr = c"setPreserveInvariance:";

type Object = *mut c_void;
type Selector = *const c_void;
type SetFlag = extern "C" fn(Object, Selector, bool);

#[link(name = "objc")]
unsafe extern "C" {
    fn objc_getClass(name: *const c_char) -> Object;
    fn object_getClass(object: Object) -> Object;
    fn sel_registerName(name: *const c_char) -> Selector;
    fn class_getInstanceMethod(class: Object, selector: Selector) -> Object;
    fn method_setImplementation(method: Object, implementation: *const c_void) -> *const c_void;
    fn objc_msgSend();
}

static SET_PRESERVE_INVARIANCE: OnceLock<SetFlag> = OnceLock::new();

/// Asks the engine for lazy shader loading, unless the compile flag cannot be kept: then it stays slow and correct.
pub fn speed_up_first_launch() {
    if std::env::var_os(STRATEGY).is_none() && keep_invariance() {
        // SAFETY: called once, on the main thread, before the renderer exists: nothing else reads this variable.
        unsafe { std::env::set_var(STRATEGY, "lazy") };
    }
}

/// Makes every `MTLCompileOptions` keep "preserve invariance" on. False when this macOS has no such setter.
fn keep_invariance() -> bool {
    if SET_PRESERVE_INVARIANCE.get().is_some() {
        return true;
    }
    let options = new_options();
    if options.is_null() {
        return false;
    }
    // SAFETY: Objective-C runtime calls on a live object; the method is checked before use, and its signature (one BOOL) is
    // public API since macOS 11. The setter sits on a private subclass, so the class is asked of the object.
    unsafe {
        let method = class_getInstanceMethod(object_getClass(options), selector(SETTER));
        send_object(options, c"release");
        if method.is_null() {
            return false;
        }
        let original = method_setImplementation(method, always_preserve as *const c_void);
        let _ =
            SET_PRESERVE_INVARIANCE.set(std::mem::transmute::<*const c_void, SetFlag>(original));
    }
    true
}

/// A new `MTLCompileOptions` the caller owns, or null without Metal.
fn new_options() -> Object {
    // SAFETY: a static class name; a null class is not messaged.
    let class = unsafe { objc_getClass(c"MTLCompileOptions".as_ptr()) };
    if class.is_null() {
        return class;
    }
    send_object(class, c"new")
}

fn selector(name: &CStr) -> Selector {
    // SAFETY: a C string that outlives the call; the runtime copies it.
    unsafe { sel_registerName(name.as_ptr()) }
}

/// Sends a message without arguments.
fn send_object(target: Object, name: &CStr) -> Object {
    // SAFETY: `objc_msgSend` cast to the method's own signature, as the Objective-C ABI asks.
    unsafe {
        let call: extern "C" fn(Object, Selector) -> Object =
            std::mem::transmute(objc_msgSend as *const c_void);
        call(target, selector(name))
    }
}

extern "C" fn always_preserve(options: Object, selector: Selector, _asked: bool) {
    if let Some(original) = SET_PRESERVE_INVARIANCE.get() {
        original(options, selector, true);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[link(name = "Metal", kind = "framework")]
    unsafe extern "C" {
        fn MTLCreateSystemDefaultDevice() -> Object;
    }

    #[test]
    fn a_later_stage_cannot_drop_the_invariance_flag() {
        // Called only so the linker keeps Metal, which the game's own process always has; a Mac without a GPU answers null.
        let _ = unsafe { MTLCreateSystemDefaultDevice() };
        assert!(keep_invariance());
        assert!(keep_invariance(), "asking twice keeps the first hook");
        let options = new_options();
        // SAFETY: `objc_msgSend` cast to each method's own signature.
        let (set, get) = unsafe {
            (
                std::mem::transmute::<*const c_void, SetFlag>(objc_msgSend as *const c_void),
                std::mem::transmute::<*const c_void, extern "C" fn(Object, Selector) -> bool>(
                    objc_msgSend as *const c_void,
                ),
            )
        };
        set(options, selector(SETTER), true); // the vertex stage
        set(options, selector(SETTER), false); // the fragment stage
        assert!(get(options, selector(c"preserveInvariance")));
        send_object(options, c"release");
    }
}
