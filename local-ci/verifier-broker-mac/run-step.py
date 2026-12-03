"""Prints the `run` block of a build.yml step, by name. Usage: run-step.py <build.yml> <step name>"""
import re, sys
text = open(sys.argv[1]).read()
lines = text.split("\n")
name = sys.argv[2]
for i, line in enumerate(lines):
    if re.match(r'\s*- name: "' + re.escape(name) + '"', line):
        for j in range(i + 1, len(lines)):
            m = re.match(r'(\s*)run: \|', lines[j])
            if m:
                body = []
                for k in range(j + 1, len(lines)):
                    if lines[k].strip() and len(lines[k]) - len(lines[k].lstrip()) <= len(m.group(1)):
                        break
                    body.append(lines[k])
                print("\n".join(body))
                sys.exit(0)
            if re.match(r'\s*- name:', lines[j]):
                break
sys.exit(f"no run block for {name}")
