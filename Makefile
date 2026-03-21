.PHONY: all build run test clean dist

# Polyglot Build Orchestrator for AXAR
# Requires: Cargo, Zig (0.13+), Go (1.22+)

all: build

build:
	@echo "[AXAR] Building Zig Crawler Static Library Native..."
	mkdir -p target/release
	zig build-lib zig/crawler.zig -O ReleaseFast -femit-bin=target/release/crawler.lib -lc
	
	@echo "[AXAR] Compiling Go Telemetry Server..."
	cd telemetry && go build -ldflags="-s -w" -o ../target/release/telemetry_server main.go
	
	@echo "[AXAR] Building Rust Titan Engine..."
	cargo build --release

run: build
	@echo "[AXAR] Booting Titan Epoch..."
	./target/release/axar

test:
	@echo "[AXAR] Executing Rust Unit & Integration Matrix..."
	cargo test --release
	
	@echo "[AXAR] Executing Go Telemetry Tests..."
	cd telemetry && go test

clean:
	cargo clean
	rm -rf target/
	rm -rf telemetry/telemetry_server
