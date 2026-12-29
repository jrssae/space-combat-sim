// Puts the hash of the crate's sources into the library (src/source_hash.rs), so the game can tell a library built from others.
#[path = "src/source_hash.rs"]
mod source_hash;

fn main() {
    for path in [
        "src",
        "Cargo.toml",
        "Cargo.lock",
        "build.rs",
        "rust-toolchain.toml",
        ".cargo/config.toml",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    let root = std::env::var("CARGO_MANIFEST_DIR").expect("cargo names the crate's folder");
    let hash = source_hash::hash_crate(root.as_ref()).expect("the crate's sources are readable");
    println!("cargo:rustc-env=SCS_SOURCE_HASH={hash}");
}
