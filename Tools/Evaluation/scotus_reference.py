"""Turns the extracted Supreme Court transcript text into speaker turns (JSON).

Keeps only the argument (from "P R O C E E D I N G S" to "(Whereupon"), dropping line
numbers, page headers/footers, section headers, stage directions and the word index.
"""
import json
import re
import sys

raw, out = sys.argv[1], sys.argv[2]
lines = []
started = False
for page in open(raw, encoding="utf-8").read().split("\f"):
    for line in page.splitlines():
        line = line.strip()
        if line in ("Official - Subject to Final Review", "Heritage Reporting Corporation") or re.fullmatch(r"\d+", line):
            continue
        line = re.sub(r"^\d{1,2}\s+", "", line)  # transcript line number
        if not started:
            started = line.replace(" ", "") == "PROCEEDINGS"
            continue
        if line.startswith("(Whereupon"):
            break
        lines.append(line)
    else:
        continue
    break

# Section headers ("ORAL ARGUMENT OF ... ON BEHALF OF THE PETITIONERS") are all caps with no colon.
def is_header(line):
    return line.isupper() and ":" not in line and any(c.isalpha() for c in line) and len(line) > 3

text = " ".join(line for line in lines if line and not is_header(line))
text = re.sub(r"\([^)]*\)", " ", text)  # (Laughter.), (10:06 a.m.)
label = r"((?:CHIEF JUSTICE|JUSTICE|MR\.|MS\.|GENERAL) [A-Z][A-Z'\-]+):"
parts = re.split(label, text)
turns = [{"speaker": parts[i], "text": " ".join(parts[i + 1].split())} for i in range(1, len(parts) - 1, 2)]
turns = [t for t in turns if t["text"]]
json.dump(turns, open(out, "w"), indent=1)

speakers = {}
for t in turns:
    speakers[t["speaker"]] = speakers.get(t["speaker"], 0) + len(t["text"].split())
print(f"{len(turns)} turns, {sum(speakers.values())} words, {len(speakers)} speakers")
for name, words in sorted(speakers.items(), key=lambda kv: -kv[1]):
    print(f"  {name:28s} {words:6d} words")
print("First turn:", turns[0]["speaker"], "-", turns[0]["text"][:160])
print("Last turn: ", turns[-1]["speaker"], "-", turns[-1]["text"][-160:])
