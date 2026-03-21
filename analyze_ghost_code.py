import os
import re
from pathlib import Path

# --- Rust Module Graph Analysis ---
RUST_SRC = "d:/Projects/axar/src"

def get_mod_declarations(filepath):
    mods = set()
    if not os.path.exists(filepath):
        return mods
    try:
        with open(filepath, 'r', encoding='utf-8') as f:
            content = f.read()
            # find `pub mod X;` or `mod X;`
            matches = re.finditer(r'^\s*(?:pub\s+)?mod\s+([a-zA-Z0-9_]+)\s*;', content, re.MULTILINE)
            for m in matches:
                mods.add(m.group(1))
    except Exception as e:
        pass
    return mods

def build_reachable_graph(start_file):
    reachable_files = set()
    queue = [start_file]
    
    while queue:
        current_file = queue.pop(0)
        if current_file in reachable_files or not os.path.exists(current_file):
            continue
        
        reachable_files.add(current_file)
        current_dir = os.path.dirname(current_file)
        current_stem = Path(current_file).stem
        
        mods = get_mod_declarations(current_file)
        for mod in mods:
            # Module could be `mod.rs` or `mod/mod.rs`
            # 1. Same dir: dir/mod.rs
            # But wait, if current is `main.rs`, it looks in `src/mod.rs` or `src/mod/mod.rs`
            search_dir = current_dir
            if current_stem != 'mod' and current_stem != 'main' and current_stem != 'lib':
                search_dir = os.path.join(current_dir, current_stem)
                
            p1 = os.path.join(search_dir, f"{mod}.rs")
            p2 = os.path.join(search_dir, mod, "mod.rs")
            
            if os.path.exists(p1):
                queue.append(p1)
            elif os.path.exists(p2):
                queue.append(p2)
                
            # Hardcoded paths bypass (like cli/mod.rs in main.rs)
            # Just do a rough fallback:
            p3 = os.path.join(RUST_SRC, f"{mod}.rs")
            p4 = os.path.join(RUST_SRC, mod, "mod.rs")
            if os.path.exists(p3) and p3 not in queue and p3 not in reachable_files:
                queue.append(p3)
            elif os.path.exists(p4) and p4 not in queue and p4 not in reachable_files:
                queue.append(p4)

    return reachable_files

all_rust_files = set()
for root, _, files in os.walk(RUST_SRC):
    for f in files:
        if f.endswith('.rs'):
            all_rust_files.add(os.path.abspath(os.path.join(root, f)))

reachable = build_reachable_graph(os.path.join(RUST_SRC, "main.rs"))
reachable_abs = {os.path.abspath(f).replace('\\', '/') for f in reachable}
all_abs = {os.path.abspath(f).replace('\\', '/') for f in all_rust_files}

orphaned = all_abs - reachable_abs

print("=== RUST GHOST CODE MODULES (ORPHANED) ===")
print(f"Total Rust Files: {len(all_abs)}")
print(f"Reachable from main.rs: {len(reachable_abs)}")
print(f"Orphaned (Dead Code): {len(orphaned)}\n")
for o in sorted(orphaned):
    print(f" - {o.split('axar/src/')[-1]}")

# --- Python IPC Analysis ---
DAEMON_PY = "d:/Projects/axar/brain/daemon.py"
IPC_RS = "d:/Projects/axar/src/ipc/mod.rs"

python_handlers = set()
try:
    with open(DAEMON_PY, 'r', encoding='utf-8') as f:
        matches = re.finditer(r'req_type\s*==\s*"([^"]+)"', f.read())
        for m in matches:
            python_handlers.add(m.group(1))
except Exception:
    pass

rust_messages = set()
try:
    with open(IPC_RS, 'r', encoding='utf-8') as f:
        # looking for variant names in MessageType enum
        content = f.read()
        enum_block = re.search(r'pub enum MessageType\s*\{([^}]+)\}', content)
        if enum_block:
            variants = re.findall(r'^\s*([A-Za-z0-9_]+),?', enum_block.group(1), re.MULTILINE)
            for v in variants:
                rust_messages.add(v)
except Exception:
    pass

print("\n=== IPC MESSAGE TYPE MISMATCH ===")
print(f"Rust defined MessageTypes: {len(rust_messages)}")
print(f"Python implemented handlers: {len(python_handlers)}")

unhandled_in_python = rust_messages - python_handlers
print("\nRust messages NOT handled by Python:")
for m in sorted(unhandled_in_python):
    print(f" - {m}")

fake_python_handlers = python_handlers - rust_messages
print("\nPython handlers NOT defined in Rust (Dummy Endpoints):")
for m in sorted(fake_python_handlers):
    print(f" - {m}")

# Go telemetry files analysis
GO_SRC = "d:/Projects/axar/telemetry"
go_files = []
go_packages = set()
for root, _, files in os.walk(GO_SRC):
    if root == GO_SRC:
        for f in files:
            if f.endswith('.go'):
                go_files.append(f)
                with open(os.path.join(root, f), 'r', encoding='utf-8') as f_obj:
                    pkg = re.search(r'^package\s+([a-z0-9_]+)', f_obj.read(), re.MULTILINE)
                    if pkg:
                        go_packages.add(pkg.group(1))

print("\n=== GO TELEMETRY SERVER ===")
print(f"Total Go files in root: {len(go_files)}")
print(f"Distinct packages declared in same root (Go Error): {len(go_packages)}")
print(f"Packages: {', '.join(go_packages)}")
