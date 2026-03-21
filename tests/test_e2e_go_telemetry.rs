use std::process::{Command, Stdio};
use std::time::Duration;
use std::net::TcpStream;
use std::io::{Write, Read};

#[test]
fn test_e2e_go_telemetry() {
    let mut child = Command::new("go")
        .arg("run")
        .arg("src/go/main.go")
        .env("PORT", "8095")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("Failed to spawn Go Telemetry Server");

    // Allow Go server some time to start mapping routes
    std::thread::sleep(Duration::from_secs(2));

    // Heavy load simulation mock client - open TCP connection
    let mut success_count = 0;
    
    // Simulate 50 concurrent-like fast sequential connections to the WebSocket upgrade port
    for _ in 0..50 {
        if let Ok(mut stream) = TcpStream::connect("127.0.0.1:8095") {
            let req = "GET /ws HTTP/1.1\r\nHost: 127.0.0.1:8095\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
            let _ = stream.write_all(req.as_bytes());
            
            let mut buf = [0; 256];
            // Just verify the server accepts and responds to the HTTP upgrade protocol cleanly
            if let Ok(bytes_read) = stream.read(&mut buf) {
                if bytes_read > 0 {
                    let response = String::from_utf8_lossy(&buf[..bytes_read]);
                    if response.contains("101 Switching Protocols") {
                        success_count += 1;
                    }
                }
            }
        }
    }

    // Clean up Go server Process
    let _ = child.kill();
    
    // The assertions
    assert!(
        success_count > 0,
        "Go server failed to negotiate WebSocket handshakes consistently. Score: {}", 
        success_count
    );
    
    println!("Successfully connected {} / 50 simulated WebSocket mock clients under load.", success_count);
}
