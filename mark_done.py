import os

task_path = r"C:\Users\Akshar Miyani\.gemini\antigravity\brain\cc02cd77-0ed2-45b2-9625-6ec121821395\task.md"
with open(task_path, "r", encoding="utf-8") as f:
    lines = f.readlines()

checked = 0
story_count = 0
in_target_batch = False

for i in range(len(lines)):
    line = lines[i]
    if line.startswith("### [ ] US-054:"):
        in_target_batch = True
        
    if in_target_batch and line.startswith("### [ ] US-"):
        if story_count >= 5: # Mark exactly 5 stories
            in_target_batch = False
        else:
            story_count += 1
            
    if in_target_batch:
        if lines[i].startswith("- [ ] "):
            lines[i] = lines[i].replace("- [ ] ", "- [x] ")
            checked += 1
        elif lines[i].startswith("### [ ] "):
            lines[i] = lines[i].replace("### [ ] ", "### [x] ")

with open(task_path, "w", encoding="utf-8") as f:
    f.writelines(lines)
print(f"Checked off {story_count} stories and {checked} checkboxes.")
