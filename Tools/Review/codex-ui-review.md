# VoiceNote UI review brief (for an independent judge)

You are reviewing **VoiceNote**, a macOS app built by another AI agent. Your job is to be an
honest, demanding judge. Use computer use to **click through every screen and button yourself**.
Don't trust the code or the README; trust only what you see on screen. Report problems plainly,
without softening. Praise only what really works. Do **not** change any code.

## What the app is meant to be

A private, fully on-device meeting and lecture notetaker, like Granola:
- It records the mic plus system audio (Zoom, Meet, Teams), transcribes with Whisper, tells
  speakers apart, and writes a summary with a local LLM.
- **Design intent:** layout and spacing like chatgpt.com / claude.ai, in a **white and green**
  palette (accent #10A37F).
  - Three panes: a recordings sidebar, the summary and notes in the middle, and a chat-style
    transcript on the right, where "Me" bubbles sit on the right.
  - A full-width recording bar along the bottom.
- Target machine: this MacBook (16 GB RAM).

## Ground rules

- Use **/Applications/VoiceNote.app**. If another VoiceNote is running (from
  `~/dev/voice-note/build`), quit it first.
- It holds the owner's **real meetings**. Never delete, rename or re-transcribe meetings you
  didn't create. Use the meeting you record yourself (step 6) for anything destructive.
- Never delete models in Settings → Models. Open the delete confirmation and press **Cancel**:
  the models take gigabytes to download again.
- Don't change privacy permissions in System Settings. Opening the pages is fine.
- When you change a setting (language, template, appearance), put it back afterwards.
- Save everything under `~/dev/voice-note/review/`:
  - the report: `review/report.md`
  - screenshots: `review/screenshots/NN-name.png`
  - exported files: `review/exports/`

## Walk through all of this

1. **First launch.** A "Welcome to VoiceNote" setup sheet should appear the first time; if it
   doesn't, say so.
   - Try both **Allow** buttons and **Get Started**.
   - Is it clear what each step does and whether it worked?
2. **Home screen** (no meeting selected): the greeting, the composer card, the template choice,
   and the recent-meeting cards. Click each.
3. **Sidebar:**
   - **New recording**.
   - **Search**:
     - Type a word that appears inside a meeting's transcript, not its title. Check that the
       meeting appears with a snippet, the match is highlighted, and the transcript scrolls to it.
     - Try a word that matches nothing.
     - Clear the search with the ⓧ.
   - Selecting meetings, the right-click menu (look, but don't delete), and the **gear** button.
4. **An existing meeting** (look only, no destructive actions):
   - Edit the title, then undo it.
   - The **template** menu, then set it back.
   - Summary buttons: **edit**, **copy**, and **regenerate** (only on your own meeting from step 6).
   - Ticking task checkboxes in the summary (untick them again).
   - The **My notes** editor.
   - The **⋯** menu:
     - **Copy Summary**, **Copy Action Items** and **Copy Transcript**: paste each into TextEdit
       and check the result.
     - **Export → Markdown / Plain Text**: save to `review/exports/` and open the files.
     - **Show Audio in Finder**.
   - The **transcript** toggle button in the toolbar.
5. **Transcript pane:**
   - The play / pause control, and clicking timestamps (does audio play from that line, and does
     the line highlight?).
   - Click a speaker name to rename it, including **This is me**. Do this on your own meeting only.
   - Right-click a "Me" bubble for **This isn't me**.
6. **Record a meeting:**
   - Start with **⇧⌘R** or the bottom bar, using the Meeting template.
   - Play speech through the speakers for about 60–90 s (a YouTube interview or podcast) and say a
     few sentences yourself.
   - While recording, check:
     - level meters, the timer, and the "No system audio" warning (if it appears, is it right?);
     - the live transcript and typing indicator, and the LIVE badge;
     - typing notes, including a person's name;
     - **Pause / Resume** (⇧⌘P).
   - Then **Stop & Summarize**. Watch the processing stages, then judge the finished transcript
     (speaker labels, accuracy) and the summary (accuracy, usefulness, formatting).
   - Afterwards try **Transcribe Again**, **Regenerate**, and finally **Delete Recording** on
     this meeting.
7. **Screen-edge recording pill.** While recording, switch to another app: a pill with VoiceNote's
   green icon, a red dot and the timer should appear on the right edge of the screen.
   - Check it stays on top of a full-screen app and when switching Spaces.
   - Check it hides when VoiceNote comes to the front, and stays up after ⌘H.
   - Hover over it: a meter, **Pause/Resume** and **Stop** should slide out. Try them.
   - Click the icon: VoiceNote should open on that meeting, including after closing its window
     with ⌘W.
   - Drag it up and down the edge, then start a new recording: it should come back at the same
     height.
   - Turn it off in Settings → General.
8. **Menu bar icon:**
   - The menu items while idle and while recording, including the time shown in the menu bar.
   - **Show "…"** and **Open VoiceNote**, including after closing the main window with ⌘W.
   - Record from the menu bar too.
9. **Settings** (gear, or ⌘,):
   - **General:** default template and spoken language. Set them back afterwards.
   - **Models:** the two pickers, the list with sizes and "In use" badges, and the delete
     confirmation (**Cancel only**).
   - Is it clear what each thing means?
10. **Window and appearance:**
   - Resize from very narrow to full screen, and collapse and expand the sidebar.
   - Switch the Mac to **Dark** appearance (System Settings → Appearance), look at every screen
     above, then switch back.
11. **Anything else you find:** keyboard navigation, VoiceOver labels on icon-only buttons, text
    that gets cut off, slow or frozen moments, crashes.

## The report (`review/report.md`)

```markdown
# VoiceNote review

## Verdict
One paragraph: would you ship this? Scores out of 10, each with a one-line reason:
visual design, usability, polish, reliability, transcript quality, summary quality.

## Bugs
One entry per bug, most severe first:
- **Severity** (blocker / major / minor)
- **Where**
- **Steps**
- **Expected vs actual**
- **Screenshot**

## Usability problems
Confusing labels, missing feedback, too many steps, unclear states.

## Visual problems
Alignment, spacing, contrast, dark mode, anything off from the chatgpt.com / claude.ai feel
or the white and green palette.

## What works well
Short.

## Top 5 fixes
In priority order, each with the reason.
```

Be specific: name the exact button and screen. When you can't test something (a permission, a
missing feature), say so; don't guess.
