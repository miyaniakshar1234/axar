use std::process::{Command, Stdio};
use std::io::{Write, BufReader, BufRead, Read};
use std::time::Duration;
use serde_json::json;

#[test]
fn test_e2e_python_ipc() {
    let mut child = Command::new("python")
        .arg("-m")
        .arg("src.python.main")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("Failed to spawn Python daemon");

    let mut stdin = child.stdin.take().expect("Failed to open stdin");
    let mut stdout = child.stdout.take().expect("Failed to open stdout");

    // Give python time to boot
    std::thread::sleep(Duration::from_millis(500));

    // Send a payload simulating what ProcessOrchestrator sends
    let payload = json!({
        "type": "EmbeddingRequest",
        "content": "fn test_ipc() { println!(\"Integration\"); }",
        "language": "rust"
    });

    let msg = format!("{}\n", serde_json::to_string(&payload).unwrap());
    
    // Write message to python's stdin
    stdin.write_all(msg.as_bytes()).expect("Failed to write to stdin");
    stdin.flush().expect("Failed to flush stdin");

    // Read the single JSON response Line
    let mut reader = BufReader::new(stdout);
    let mut response_line = String::new();
    
    // We set a timeout natively by using threads or try_read in production, but here we block
    let bytes_read = reader.read_line(&mut response_line).expect("Failed to read from python");
    
    assert!(bytes_read > 0, "No response from Python daemon");
    
    // Verify it's valid JSON
    let response_json: serde_json::Value = serde_json::from_str(&response_line)
        .expect("Python did not return valid JSON");

    // The ML output should contain embeddings or an error
    assert!(
        response_json.get("error").is_none(),
        "Python ML script returned an error: {:?}",
        response_json.get("error")
    );
    
    // Optionally assert specific fields
    println!("Received valid IPC JSON: {}", response_json);

    // Clean up
    let _ = child.kill();
}
