<div align="center">

<img src="./assets/readme/hero.svg" width="100%" alt="ZPocket — take your ZCode coding agent anywhere from your phone">

[简体中文](README.md) | **English**

</div>

---

# ZPocket — Open-Source Android Client for ZCode Desktop Coding Agent

**ZPocket** is an Android companion client for the [ZCode](https://github.com/zai-org/ZCode) desktop coding agent — review tasks, approve permissions, read sessions, and download the files your agent produces, straight to your phone.

> Forked from [zcode-pocket](https://github.com/JZYLukis/zcode-pocket) (Apache-2.0) with an independent update channel and roadmap. Current release: v1.12.1 (aligned with ZCode Desktop 4.2.0; compatible with 3.18.0–4.2.3). 中文文档见 [README.md](README.md)。

| Artifacts · one-tap save | Tap file paths in chat | Session menu |
| --- | --- | --- |
| ![Artifact file card](docs/screenshots/file-card-dark.jpg) | ![Path actions](docs/screenshots/path-actions-dark.jpg) | ![Session menu](docs/screenshots/session-menu-dark.jpg) |

## Highlights

- **Full session control on the go** — live task status, one-tap permission approvals, streaming output
- **Take the artifacts with you** — per-file and batch download of workspace files into your phone's `Downloads/ZPocket/`, with progress and cancel
- **Tap-able file paths** — file paths mentioned by the agent open an action sheet: preview / save / copy path
- **In-app text, PDF & workspace image previews** — text/PDF attachments and workspace raster images (≤16MB) open in-app (selectable text, paged PDF, pinch-zoom image) with one-tap save/share; oversized files fall back to streaming save-to-phone
- **Share straight into ZPocket** — Android Share (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`) sends text, links or files from other apps directly into an existing or new task without auto-sending
- **Redacted diagnostic log export** — export in-memory logs from Settings → About with tokens, keys, usernames in paths and device IDs automatically stripped (zero telemetry)
- **Undo for slips** — pin, archive and quota-reminder dismissals can be undone from the confirmation message; personal quota reminders can be turned off for the current quota period
- **Self-hosted update channel** — update manifest and APKs are served from your own server; in-app one-tap updates with SHA-256 + signature verification

## Requirements

- Android 7.0+
- A desktop running [ZCode](https://github.com/zai-org/ZCode), signed in with the same account

## Build

```bash
# Flutter 3.47+ / JDK 17 / Android SDK
flutter build apk --release --split-per-abi
```

See the [Chinese README](README.md) for the self-hosted update channel, release tooling, and design docs.

## Credits & License

Apache-2.0. Built on [zcode-pocket](https://github.com/JZYLukis/zcode-pocket) — the protocol implementation and most of the UI come from it; upstream updates are merged via the `upstream` remote. ZCode itself is [zai-org/ZCode](https://github.com/zai-org/ZCode). See [LICENSE](LICENSE), [THIRD-PARTY-NOTICES.md](app/THIRD-PARTY-NOTICES.md) and [NOTICE-ZCode.md](app/NOTICE-ZCode.md).
