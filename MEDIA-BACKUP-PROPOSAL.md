# Proposal for a media backup CLI

**Draft for discussion · December 18, 2026 · Working command name `mb`**

## Decision requested

Approve a small Windows pilot using Node.js and TypeScript to coordinate Instagram and TikTok backups. Start with one account on each platform and a copy of its existing archive. Keep the PowerShell scripts available until the pilot demonstrates that a second run skips completed items and recovers missed ones.

The proposed CLI would own account settings, file organization, backup history and recovery. The official yt-dlp and gallery-dl executables would handle extraction and downloads. No forks or third-party npm wrappers are required. This document proposes a design only. The commands below are examples.

## A routine backup

Today a backup round can involve choosing several scripts, entering the same profile and browser details, and checking separate logs. The goal is to configure each account once and run `mb sync` whenever a new backup is due.

```powershell
mb setup
mb doctor
mb add instagram @example_ig --media photos,videos
mb add tiktok @example_tt --media photos,videos
mb sync --dry-run
mb sync
mb status
mb retry --failed
mb verify
```

Setup would remember the destination and browser, with Vivaldi offered first. Each account could override the destination to reuse an existing folder. A one-time command such as `mb instagram @example_ig --photos` would leave the saved schedule and account selection unchanged.

The preview may contact the platforms to discover posts. It must leave media files and backup history unchanged, avoid paid services and label uncertain counts. A completed run should report new, previously saved, failed and unresolved items per account. A failed discovery must be distinguishable from a successful check that found nothing new.

## Why TypeScript and Node.js

The maintainer already knows Node.js. The main work involves launching processes, validating metadata and coordinating files. TypeScript provides a common model for the different results each engine returns. Choosing this stack also means supporting a Node runtime and managing separate downloader installations.

Python would be a strong choice if direct access to the yt-dlp Python API became essential. Go would be worth revisiting if distributing a compiled CLI became the overriding goal. Either approach would still require a plan for updating and testing the download engines.

| Responsibility | Proposed starting point |
| --- | --- |
| Commands and prompts | Commander.js and Clack |
| Process execution | Node.js `child_process.spawn` with argument arrays and shell execution disabled |
| Configuration and metadata | Local configuration validated with Zod |
| Backup history | SQLite with versioned schema migrations |
| Diagnostics | Pino with sensitive fields removed |
| Development and testing | pnpm, Vitest and GitHub Actions on Windows |

## Engine boundaries

| Media | First approach | What the pilot must establish |
| --- | --- | --- |
| Instagram videos and Reels | gallery-dl discovery and yt-dlp downloads | Preserve post identity and handle mixed carousels |
| TikTok videos | yt-dlp | Find unseen posts after archived or pinned entries |
| Instagram photos | gallery-dl | Preserve every image in a carousel and exclude video thumbnails |
| TikTok photo posts | gallery-dl | Confirm profile discovery and individual slide downloads with an authorized account |

Each adapter should report its installed version, supported operations and any missing prerequisites. It should translate engine output into a shared record containing the platform, account, post ID, media ID or slide position, type, source URL and outcome. Prefer machine-readable output. Treat unexpected formats as explicit errors and retain enough redacted context to diagnose them.

Start with installed executables and record the versions used for each run. `mb doctor` should check executable locations, version compatibility, destination access, database health and whether FFmpeg is needed. Browser detection alone cannot establish that a session works. Offer a separate opt-in login check.

Keep automatic updates out of the pilot. Later, `mb update` and `mb rollback` could manage application-owned copies from verified upstream releases. Preserve the last working version and run compatibility checks before switching. Never silently replace a system installation or invoke a paid Apify actor.

## Protecting existing backups

1. **Inventory first.** Read copies of existing archives, metadata sidecars and file paths. Recognize `Instagram-download-archive.txt`, `download-archive.txt`, `Instagram-Full-Archive-media.txt` and `TikTok-Photos-archive.txt`. Inspect each format separately. Show matched, missing and ambiguous records before importing anything.
2. **Track individual media.** Use stable platform media IDs where available. Fall back to the post ID and slide position when reliable. Preserve original engine IDs for matching. A completed video or parent post cannot prove that every photo was saved.
3. **Reconcile safely.** Keep the SQLite database local and allow media on a network share. Preserve original files and archive lists. Flag uncertain matches for review. Never infer a duplicate solely from a title, changing view count or temporary download URL.
4. **Recover from interruptions.** Stage downloads beside the destination, validate the result, then finalize the file and record completion. Reconcile files left between those steps on restart. If the share disappears, pause writes and report the problem without marking the library missing.
5. **Verify independently.** Record file sizes and SHA-256 checksums. Let `mb verify` report missing or changed files without deleting or replacing anything. Prevent concurrent runs from writing to the same account.

Keep browser cookies, tokens, account lists, local paths, database files and raw metadata out of source control. Pass browser selection to the engine and redact sensitive output before logging. Respect account access and rate limits. Back up only media the operator is authorized to save.

## Pilot and acceptance tests

| Scenario | Required result |
| --- | --- |
| Run twice with unchanged input | Second run saves zero new files and leaves prior files unchanged |
| Archived pinned post precedes a new post | New post is discovered and saved |
| One slide fails in a mixed carousel | Retry saves only the missing slide |
| Browser cookies unavailable or output format changes | Account is marked incomplete with an actionable error and a nonzero exit code |
| Network share disconnects mid-transfer | No false completion or silent fallback to another folder |
| Preview or import encounters ambiguous history | Originals remain unchanged and uncertain matches are reported |

Use simulated executables and synthetic fixtures in CI. Test argument handling, archive import, output parsing, retries and exit codes without real credentials. Then run a small, authorized live comparison against the PowerShell results in a separate destination. Compare media IDs and slide counts, then repeat the run. Record the engine versions and any coverage gaps before switching workflows.

## Rollout and open decisions

- **First milestone** — Read-only inventory, `doctor` and preview for one account per platform. Validate photo discovery before committing to full coverage.
- **Second milestone** — Implement sync, retry, status and verification. Retain the existing scripts as a fallback and avoid running both workflows on the same destination concurrently.
- **Later** — Evaluate Stories, reposts, scheduling, managed engine updates and an explicitly enabled Apify fallback. Decide whether the implementation warrants its own repository.

The main deployment question is whether backups will run on the Windows computer with the Vivaldi session or independently on a media server. Start on Windows. A server deployment needs its own authentication and storage tests before unattended runs are enabled.

## Technical references

- [Node.js child processes](https://nodejs.org/api/child_process.html) for launching executables and consuming output.
- [yt-dlp integration guidance](https://github.com/yt-dlp/yt-dlp#embedding-yt-dlp) for structured output and the Python API alternative.
- [gallery-dl project](https://github.com/mikf/gallery-dl) and [configuration reference](https://github.com/mikf/gallery-dl/blob/master/docs/configuration.rst) for extractor options and archive behavior.
