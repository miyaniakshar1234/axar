use std::env;
use std::process::Command;

fn main() {
    // Tell Cargo that if the given file changes, to rerun this build script.
    println!("cargo:rerun-if-changed=zig/crawler.zig");

    let out_dir = env::var("OUT_DIR").unwrap();

    let lib_name = if cfg!(target_os = "windows") {
        "crawler.lib"
    } else {
        "libcrawler.a"
    };

    // Execute the Zig compiler
    let status = Command::new("zig")
        .args(&[
            "build-lib",
            "zig/src/core/crawler.zig",
            "-O",
            "ReleaseFast",
            "-lc",
            &format!("-femit-bin={}/{}", out_dir, lib_name)
        ])
        .status()
        .expect("Failed to execute Zig compiler. Is Zig installed and in PATH?");

    if !status.success() {
        panic!("Zig compilation failed");
    }

    // Execute the Go compiler for telemetry static linking (Task 453)
    let go_lib_name = if cfg!(target_os = "windows") {
        "telemetry.lib"
    } else {
        "libtelemetry.a"
    };

    println!("cargo:rerun-if-changed=src/go/main.go");
    let go_status = Command::new("go")
        .args(&[
            "build",
            "-buildmode=c-archive",
            "-o",
            &format!("{}/{}", out_dir, go_lib_name),
            "src/go/main.go"
        ])
        .status();

    if let Ok(st) = go_status {
        if !st.success() {
            println!("cargo:warning=Go compilation failed, telemetry will be disabled or mocked.");
        }
    } else {
        println!("cargo:warning=Failed to execute Go compiler. Is go installed and in PATH?");
    }

    // Link the generated static library
    println!("cargo:rustc-link-search=native={}", out_dir);
    println!("cargo:rustc-link-lib=static=crawler");
    // Only link Go telemetry if compiling CGo archives succeeds naturally
    if std::path::Path::new(&format!("{}/{}", out_dir, go_lib_name)).exists() {
        println!("cargo:rustc-link-lib=static=telemetry");
        if cfg!(target_os = "macos") {
            println!("cargo:rustc-link-lib=framework=CoreFoundation");
            println!("cargo:rustc-link-lib=framework=Security");
        } else if cfg!(target_os = "linux") {
            println!("cargo:rustc-link-lib=pthread");
        } else if cfg!(target_os = "windows") {
            println!("cargo:rustc-link-lib=ws2_32");
            println!("cargo:rustc-link-lib=ntdll");
        }
    }
}
