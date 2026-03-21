use std::env;
use std::process::Command;

fn main() {
    // Tell Cargo that if the given file changes, to rerun this build script.
    println!("cargo:rerun-if-changed=zig/crawler.zig");

    if cfg!(target_os = "windows") {
        println!("cargo:warning=Skipping Zig crawler build on Windows host");
        return;
    }
    
    let out_dir = env::var("OUT_DIR").unwrap();

    // Execute the Zig compiler
    let status = Command::new("zig")
        .args(&[
            "build-lib",
            "zig/crawler.zig",
            "-O",
            "ReleaseFast",
            "-lc",
            &format!("-femit-bin={}/crawler.lib", out_dir)
        ])
        .status()
        .expect("Failed to execute Zig compiler. Is Zig installed and in PATH?");

    if !status.success() {
        panic!("Zig compilation failed");
    }

    // Link the generated static library
    println!("cargo:rustc-link-search=native={}", out_dir);
    println!("cargo:rustc-link-lib=static=crawler");
}
