// The hash of the crate's sources: build.rs puts it into the library, and a game started from a source checkout asks the library
// to hash the sources lying there, so a library built from others is noticed. build.rs includes this file, so it uses std only.
// A library older than a change to the rules here still notices: it hashes with its own rules, and this file is a source too.

use std::fs;
use std::io;
use std::path::Path;

/// What decides the library besides `src/`. A path the crate does not have counts as absent.
const FILES: [&str; 5] = [
    ".cargo/config.toml",
    "Cargo.lock",
    "Cargo.toml",
    "build.rs",
    "rust-toolchain.toml",
];
const SEED: u64 = 0xcbf2_9ce4_8422_2325;
/// Odd, so that no step loses a difference.
const FACTOR: u64 = 0x9e37_79b9_7f4a_7c15;

/// The hash of the crate in `root`, in hex: every file's path and content in a fixed order, the same on every OS and with
/// either line ending.
pub fn hash_crate(root: &Path) -> io::Result<String> {
    let mut paths: Vec<String> = FILES
        .iter()
        .filter(|path| root.join(path).is_file())
        .map(|path| path.to_string())
        .collect();
    rust_files(root, "src", &mut paths)?;
    paths.sort_unstable();
    let mut hash = SEED;
    for path in &paths {
        let mut content = fs::read(root.join(path))?;
        // A Windows checkout may hold CRLF.
        if content.contains(&b'\r') {
            content.retain(|&byte| byte != b'\r');
        }
        hash = add(hash, path.as_bytes());
        hash = add(hash, &content);
    }
    Ok(format!("{hash:016x}"))
}

/// Adds the `.rs` files under `folder` to `out`, with `/` between names. An editor's hidden files and backups are not sources.
fn rust_files(root: &Path, folder: &str, out: &mut Vec<String>) -> io::Result<()> {
    for entry in fs::read_dir(root.join(folder))? {
        let entry = entry?;
        let name = entry.file_name().to_string_lossy().into_owned();
        if name.starts_with('.') {
            continue;
        }
        let path = format!("{folder}/{name}");
        if entry.file_type()?.is_dir() {
            rust_files(root, &path, out)?;
        } else if name.ends_with(".rs") {
            out.push(path);
        }
    }
    Ok(())
}

/// Mixes `bytes` and their count into `hash`, eight bytes a step: a start of the game waits for this. Not for secrets.
fn add(hash: u64, bytes: &[u8]) -> u64 {
    let mix = |hash: u64, word: u64| (hash.rotate_left(5) ^ word).wrapping_mul(FACTOR);
    let mut hash = mix(hash, bytes.len() as u64);
    let (words, rest) = bytes.as_chunks::<8>();
    for word in words {
        hash = mix(hash, u64::from_le_bytes(*word));
    }
    let mut last = [0; 8];
    last[..rest.len()].copy_from_slice(rest);
    mix(hash, u64::from_le_bytes(last))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    /// A small crate in a folder of its own, removed at the end of the test.
    struct Crate(PathBuf);

    impl Crate {
        fn new(name: &str) -> Self {
            let root =
                std::env::temp_dir().join(format!("scs_source_hash_{}_{name}", std::process::id()));
            let _ = fs::remove_dir_all(&root);
            fs::create_dir_all(root.join("src/part")).unwrap();
            let made = Crate(root);
            made.write("Cargo.toml", "[package]\n");
            made.write("src/lib.rs", "mod part;\n");
            made.write("src/part/a.rs", "// a\n");
            made
        }

        fn write(&self, path: &str, text: &str) {
            fs::write(self.0.join(path), text).unwrap();
        }

        fn hash(&self) -> String {
            hash_crate(&self.0).unwrap()
        }
    }

    impl Drop for Crate {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn line_endings_and_other_files_do_not_count() {
        let made = Crate::new("same");
        let before = made.hash();
        made.write("src/lib.rs", "mod part;\r\n");
        made.write("src/.#lib.rs", "an editor's lock");
        made.write("src/lib.rs~", "an editor's backup");
        made.write("notes.md", "not a source");
        assert_eq!(made.hash(), before);
    }

    #[test]
    fn every_change_to_a_source_counts() {
        let made = Crate::new("changed");
        let mut seen = vec![made.hash()];
        made.write("src/part/a.rs", "// b\n");
        seen.push(made.hash());
        made.write("src/part/b.rs", "");
        seen.push(made.hash());
        fs::rename(made.0.join("src/part/b.rs"), made.0.join("src/part/c.rs")).unwrap();
        seen.push(made.hash());
        fs::remove_file(made.0.join("src/part/a.rs")).unwrap();
        seen.push(made.hash());
        made.write("Cargo.lock", "libm 1\n");
        seen.push(made.hash());
        made.write("rust-toolchain.toml", "1.0\n");
        seen.push(made.hash());
        let count = seen.len();
        seen.sort();
        seen.dedup();
        assert_eq!(seen.len(), count, "each step gave a new hash");
    }

    #[test]
    fn this_build_holds_the_hash_of_its_own_sources() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"));
        assert_eq!(hash_crate(root).unwrap(), env!("SCS_SOURCE_HASH"));
    }

    // The hash reads only `.rs` files, so nothing else may be compiled in.
    #[test]
    fn no_source_pulls_in_another_kind_of_file() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"));
        let mut paths = Vec::new();
        rust_files(root, "src", &mut paths).unwrap();
        for path in paths {
            let text = fs::read_to_string(root.join(&path)).unwrap();
            for name in ["str", "bytes"] {
                assert!(
                    !text.contains(&format!("include_{name}!")),
                    "{path} compiles in a file source_hash does not read"
                );
            }
        }
    }
}
