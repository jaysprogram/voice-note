# Accuracy evaluation

Scores VoiceNote's transcript against a professional reference transcript: word error rate
(WER) from a full word alignment, and how often words are attributed to the right speaker.

## Test recording

Supreme Court oral argument **Crowther v. Board of Regents of the University System of Georgia**
(No. 25-183, argued November 30, 2026): 94.7 minutes, 12 speakers, official transcript by
Heritage Reporting. Audio and transcript are published on supremecourt.gov (not stored here).

## Run it

```sh
# 1. Reference: PDF → text → speaker turns
swift Tools/Evaluation/pdftext.swift 25-183_dafi.pdf reference-raw.txt
python3 -I Tools/Evaluation/scotus_reference.py reference-raw.txt reference.json

# 2. A meeting folder holding the audio as the system track (as if heard on a call)
ID=$(uuidgen); mkdir -p work/$ID
afconvert -f caff -d LEF32@16000 -c 1 25-183.mp3 work/$ID/system.caf
echo "{\"id\":\"$ID\",\"title\":\"New meeting\",\"createdAt\":\"2026-12-04T00:00:00Z\",\"duration\":0,\"template\":\"meeting\",\"status\":{\"ready\":{}},\"notes\":\"\",\"summary\":\"\",\"speakers\":[],\"utterances\":[]}" > work/$ID/meeting.json

# 3. The app's real pipeline (debug build) → work/result.json; live path → work/live-result.json
make app
build/VoiceNote.app/Contents/MacOS/VoiceNote --demo --process work/$ID
build/VoiceNote.app/Contents/MacOS/VoiceNote --demo --live work/$ID --fast

# 4. Score
swiftc -O Tools/Evaluation/score.swift -o score
./score reference.json work/result.json
```

## Results (2026-12-04, M6 MacBook, 16 GB)

| | Final pass | Live (while recording) |
|---|---|---|
| Word error rate | **5.8%** | 6.2% |
| WER not counting stutters the reference writes out ("of -- of") | **4.9%** | 5.3% |
| Speakers found (12 real) | 13 | n/a (one "Others" label live) |
| Words attributed to the right speaker | **98.6%** | n/a |
| Processing time for 94.7 min | 5 min 3 s (transcribe 2:44, speakers 0:27, summary) | keeps up in real time at ~43% of compute |
| Peak memory | 6.1 GB (single-pass summary) | |

Most remaining errors are names and legal terms (*Cannon* → "canon", *Stoneridge* → "ridge",
*Schulman* → "Shulman") and short interjections ("Right.") spoken over someone else.
