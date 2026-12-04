# Tau

Native macOS desktop client for [Pi](https://github.com/earendil-works/pi), designed with a clean DeepSeek Harness-inspired interface.

## Features

- **Native macOS App (Swift 6 + SwiftUI + AppKit)**: Fast, lightweight, zero Electron/WebView overhead.
- **Self-Contained Pi Runtime**: Bundles the standalone `pi` binary into `Tau.app/Contents/Resources/pi/` and manages it in `~/Library/Application Support/Tau/pi-runtime/` without depending on any external Node.js or local source folder.
- **Workspace & Session Management**: Groups `~/.pi/agent/sessions/` by workspace directory, supports ephemeral sessions (`--no-session`), session search, and quick workspace switching.
- **Rich Streaming & Extension UI**: Renders Markdown, copyable code blocks, collapsible thinking blocks, structured tool execution cards, slash-command autocomplete (`/`), image attachments/paste, and full Pi RPC Extension UI (`select`, `confirm`, `input`, `editor`, `notify`, `setStatus`, `setWidget`).
- **Extensions & Skills**: Built-in manager for `~/.pi/agent/extensions`, `~/.pi/agent/skills`, `~/.agents/skills`, and `pi install` / `pi remove` packages.
- **Dual GitHub Updaters**:
  - Update Pi runtime directly from `earendil-works/pi` releases (with SHA-256 verification).
  - Update Tau itself from `callum-albert/Tau` releases.

## Build & Bundle

```bash
bash scripts/bundle-app.sh
open dist/Tau.app
```
