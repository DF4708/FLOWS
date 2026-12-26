//! Shared checker for the tool-enforceable rules of the local coding standards.
#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used, clippy::dbg_macro)]

pub mod ci_rules;
pub mod engine;
pub mod exceptions;
pub mod general;
pub mod lex;
pub mod manifest;
pub mod repo;
pub mod rules;
pub mod rust_rules;
pub mod swift_rules;
