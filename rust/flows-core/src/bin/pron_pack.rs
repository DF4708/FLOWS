// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! `pron_pack` — turns the pinned `cmudict.dict` into the packed, read-only
//! `cmudict.pron` the app maps (V7). Never ships on-device. Pure std.
//!
//! ```text
//! pron_pack <cmudict.dict> <out.pron>
//! ```
//!
//! The packing rules live in `flows_core::pronounce::pack`; this only reads
//! the source and writes the result, then reads it back and checks the
//! checksum so a bad write never leaves a table behind.

use flows_core::pronounce;
use std::process::ExitCode;

fn run(src: &str, dst: &str) -> Result<usize, String> {
    let text = std::fs::read_to_string(src).map_err(|e| format!("read {src}: {e}"))?;
    let packed = pronounce::pack(&text)?;
    std::fs::write(dst, &packed).map_err(|e| format!("write {dst}: {e}"))?;
    let back = std::fs::read(dst).map_err(|e| format!("read back {dst}: {e}"))?;
    if back != packed || pronounce::check(&back) != 1 {
        return Err("the file written does not read back".to_string());
    }
    Ok(packed.len())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let [_, src, dst] = args.as_slice() else {
        eprintln!("usage: pron_pack <cmudict.dict> <out.pron>");
        return ExitCode::from(2);
    };
    match run(src, dst) {
        Ok(bytes) => {
            println!("pron_pack: wrote {dst} ({bytes} bytes)");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("pron_pack: {e}");
            ExitCode::FAILURE
        }
    }
}
