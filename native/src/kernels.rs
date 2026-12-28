//! The kernels: every query and step over the core's rows (M4-T15, docs/architecture.md 17.13), with no engine type in
//! this file. A kernel takes plain Rust data (the core's rows and bolts, slices, its own structs) and Godot's maths
//! builtins, and returns plain data; every engine read and write stays in the core's sync points and in the flight step's
//! force application. `test_sim_core` reads this file and fails on any engine type, so a kernel cannot grow an engine
//! call unnoticed (T18's threads need exactly that).
#![allow(clippy::too_many_arguments)]

pub mod contact;
pub mod sweep;
pub mod ram;
pub mod flight;
pub mod pilot;
pub mod round;
pub mod bars;
pub mod statics;
pub mod rock_stream;

#[cfg(test)]
mod tests;
