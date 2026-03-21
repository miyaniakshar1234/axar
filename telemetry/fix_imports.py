import os
import re

base = r'd:\Projects\axar\telemetry'

# Move directories to internal/ if they exist
dirs_to_move = ['db', 'metrics', 'middleware', 'models', 'services', 'handlers', 'server', 'websocket']
os.makedirs(os.path.join(base, 'internal'), exist_ok=True)

import shutil

for d in dirs_to_move:
    src = os.path.join(base, d)
    if os.path.exists(src) and os.path.isdir(src):
        dst = os.path.join(base, 'internal', d)
        if not os.path.exists(dst):
            shutil.move(src, dst)

# Now, update ALL .go files recursively
for root, dirs, files in os.walk(base):
    for f in files:
        if not f.endswith('.go'): continue
        path = os.path.join(root, f)
        with open(path, 'r', encoding='utf-8') as file:
            content = file.read()
            
        # Replace "telemetry/ with "axar-telemetry/internal/
        content = re.sub(r'\"telemetry/(\w+)\"', r'"axar-telemetry/internal/\1"', content)
        
        with open(path, 'w', encoding='utf-8') as file:
            file.write(content)
print('Done moving and updating imports.')
