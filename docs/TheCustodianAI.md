# AXAR — The Custodian Chat

> _Your code, explained to you, by your own machine._
> **Created by: Aksharbhai Miyani**

---

## 1. The Local AI Assistant

When developers have a question about their system, they typically leave the terminal, open a browser, search StackOverflow, or ask a generic AI like ChatGPT.

The problem? **Generic AI doesn't know your machine.**

AXAR introduces **The Custodian Chat**, an AI assistant that lives in your terminal and has complete context of your entire developer environment:

- It knows every project you've written.
- It knows your preferred architecture patterns.
- It knows exactly which versions of Rust, Node, or Python you have installed.
- It knows what space is safe to clean up.
- **It runs 100% locally.**

---

## 2. Local AI Inference (The Python Brain)

AXAR uses `llama-cpp-python` to run a quantized GGUF model locally. By default, it recommends a model specifically tuned for code and reasoning (e.g., `deepseek-coder-6.7b-instruct.Q4_K_M.gguf`).

### 2.1 Why Local?

1. **Privacy**: Your code never leaves your machine. You can safely ask AXAR to analyze thousands of files across dozens of client projects or proprietary codebases without NDA violations.
2. **Speed**: No network latency for inference.
3. **Offline**: Works on an airplane.

If the user desires, they can explicitly opt-in to use cloud providers (like Anthropic Claude via OpenRouter) via their `~/.axar/config.yml`. But the default is entirely local.

---

## 3. The Context Window Strategy

When you chat with AXAR, how does it know about your system without sending 100 GB of code into the context window? 

AXAR uses **RAG (Retrieval-Augmented Generation)** implemented in the Python Brain using `sentence-transformers` and SQLite.

### 3.1 Scenario: Asking "What should I learn next?"

```text
◈ axar › chat ───────────────────────────────────────────────────────

  [You] What technology should I learn next?

  [AXAR] I analyzed your 94 projects and your developer timeline.
         You have built 47 React applications, but 0 of them use 
         a state management library like Redux or Zustand. You 
         also have never written a test suite.

         I recommend learning Test-Driven Development (TDD) using 
         Jest or Vitest. It is your biggest architectural blind spot.
```

**How AXAR built this prompt internally:**
1. The Rust Orchestrator detects the query type.
2. It queries SQLite for the Developer Stats (language DNA, project types).
3. It passes this JSON summary to the Python Brain via the Unix Socket.
4. The Python Brain injects this precise, dense context into the local LLM system prompt.
5. The LLM generates the response.

### 3.2 Scenario: Asking about a specific project

```text
◈ axar › chat ───────────────────────────────────────────────────────

  [You] Why is `my-startup` failing to build `target/`?

  [AXAR] I see `my-startup` is a Rust project. You recently updated
         your global Rust toolchain to 1.77.0. However, the 
         `rust-toolchain.toml` in `my-startup` is pinned to 1.70.0,
         which is missing the `async fn` in trait features used in 
         `src/payment.rs`.

         Update the toolchain file to use 1.75+ or remove it to use 
         your system default.
```

**How AXAR built this prompt internally:**
1. Rust detects the project context (`my-startup`).
2. Rust does a fast scan of `rust-toolchain.toml` and the system `rustc --version`.
3. The discrepancy represents context injected into the prompt.
4. The LLM combines the discrepancy with its internal knowledge of Rust features.

---

## 4. Chat Interface Features

- **Context-Aware Switching**: If you open the chat while inside the `projects > my-startup` screen, the chat automatically assumes you are talking about that project.
- **Direct Actions**: The AI can propose actions (e.g., _"Clean up 18GB of node_modules to fix this space issue?"_). You can press `Y` in the chat to immediately execute the suggested AXAR command.
- **Code Explainability**: Press `E` on any file in the Project Universe explorer to immediately open the Chat with a line-by-line explanation of what that file does and why it was written that way.

The Custodian isn't just a chatbot wrapper; it is an intelligent lens over your exact, actual filesystem realities.
