# Apple Color Emoji: GitHub macOS runner check

This repository is a small diagnostic only. It checks whether a standard GitHub-hosted macOS 26 runner exposes Apple's `AppleColorEmoji` font through Core Text, records the font metadata Core Text can report, and renders a four-sample PNG preview.

**Do not add your original puzzle image, CSV, private keys, tokens, or other challenge data to this repository.** This workflow does not need any of those files.

## 1. Create a public diagnostic repository

On GitHub, create a new **public** repository named `apple-emoji-font-check`. Do not initialize it with a README, license, or `.gitignore` because this folder already contains a README.

Public repositories can use GitHub's standard hosted runners without consuming included minutes. Keep this repository limited to the generic diagnostic files in this folder.

## 2. Upload these files

Upload the contents of this folder to the repository root. Preserve the paths:

```text
.github/workflows/check-apple-emoji.yml
.github/workflows/export-apple-emoji-glyphs.yml
scripts/check_apple_emoji.swift
scripts/export_apple_emoji_glyphs.swift
README.md
```

The `.github` folder may be hidden in Windows File Explorer; enable **View → Show → Hidden items** if needed.

## 3. Run the workflows

### A. Quick Smoke Check
1. Open the repository on GitHub.
2. Select **Actions**.
3. Select **Check Apple Color Emoji on macOS**.
4. Select **Run workflow**, then confirm **Run workflow**.
5. Open the completed run and download the `apple-emoji-diagnostic` artifact (`font-report.txt` and `apple-emoji-smoke-test.png`).

### B. Full Glyph Export (All Font Glyphs)
1. In **Actions**, select **Export All Apple Color Emoji Glyphs on macOS**.
2. Select **Run workflow**, then confirm **Run workflow**.
3. Download the `apple-emoji-all-glyphs` artifact containing:

```text
export-summary.txt
export-sample-grid.png
glyph-index.tsv
glyphs/*.png
```

## 4. Send back the evidence

Upload `font-report.txt` and `apple-emoji-smoke-test.png` here. We will inspect the reported font identity/version and the actual rendered preview before writing the full reference-image exporter.

## Notes

- The workflow uses the `macos-26` standard hosted runner.
- It uses Swift, AppKit and Core Text already supplied by macOS; no third-party font package is installed.
- The workflow only checks and uses the font installed on the runner. It does not copy the font file into the repository or artifact.
- A successful smoke test does not prove that every Unicode 17.0 emoji or mixed-skin-tone sequence is supported. Full sequence coverage is a separate verification step.
