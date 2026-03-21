import os
import re
import shutil

TELEMETRY_DIR = r"d:\Projects\axar\telemetry"

def fix_go_packages():
    if not os.path.exists(TELEMETRY_DIR):
        print("Telemetry dir not found.")
        return
        
    for filename in os.listdir(TELEMETRY_DIR):
        if filename.endswith(".go") and filename != "main.go" and filename != "server.go":
            filepath = os.path.join(TELEMETRY_DIR, filename)
            pkg_name = None
            
            with open(filepath, 'r', encoding='utf-8') as f:
                content = f.read()
                match = re.search(r"^package\s+(\w+)", content, re.MULTILINE)
                if match:
                    pkg_name = match.group(1)
                    
            if pkg_name and pkg_name not in ["main", "telemetry"]:
                # Create subdir
                pkg_dir = os.path.join(TELEMETRY_DIR, pkg_name)
                os.makedirs(pkg_dir, exist_ok=True)
                
                # Move file
                dest = os.path.join(pkg_dir, filename)
                shutil.move(filepath, dest)
                print(f"Moved {filename} -> {pkg_name}/")

if __name__ == "__main__":
    fix_go_packages()
