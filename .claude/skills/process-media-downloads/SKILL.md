---
name: process-media-downloads
description: >-
  Processes completed Transmission downloads on the ThinkPad Jellyfin homelab:
  inventory ~/stuff/downloads/completed, dry-run organize-media.py, move
  normalized files into ~/stuff/media (video) and ~/stuff/audiobooks (books),
  remove processed torrents from Transmission, update parsing rules in
  jellyfin-deployment, and walk the user through dry-run review before apply.
  Use when organizing new downloads, normalizing media names, running
  organize-media.py, or preparing Jellyfin library imports on thinkpad.
---

# Process Media Downloads

Guides the **completed-downloads → Jellyfin library** workflow on the ThinkPad. **Human approves the dry-run plan** before any `--apply`. Agent inventories, runs the script, summarizes, edits `organize-media.py` when needed, and **always cleans up** processed torrents afterward.

## Where am I running? (check first)

This skill runs either **on the ThinkPad itself** (preferred: `ssh` in, run `claude`) or from the Mac dev machine.

```bash
[ -d ~/stuff/downloads/completed ] && echo thinkpad || echo mac
```

| | On the ThinkPad (local mode) | On the Mac (remote mode) |
|---|---|---|
| Repo | `~/homelab/jellyfin-deployment` (dev and runtime are the same checkout) | `~/workspace/jellyfin-deployment` for edits; script still runs from `~/homelab/jellyfin-deployment` on the ThinkPad |
| Commands below | run as written | wrap each in `ssh maz@192.168.63.2 '…'` |
| Script edits | edit `~/homelab/jellyfin-deployment` directly | edit on the Mac, then sync (Phase 2) |
| `sudo` | will prompt for a password Claude can't type — ask the human to run it | same |

All commands below are written for **local mode**.

Read first: `scripts/README.md` in the repo (CLI, architecture, extension guide).

## Paths

| | |
|---|---|
| ThinkPad SSH (from Mac) | `maz@192.168.63.2` |
| Completed downloads | `~/stuff/downloads/completed/` |
| Jellyfin video library | `~/stuff/media/` (container `/media`) |
| Jellyfin audiobook library | `~/stuff/audiobooks/` (container `/audiobooks`) |
| Transmission container | `transmission-vpn` |
| Script (ThinkPad) | `~/homelab/jellyfin-deployment/scripts/organize-media.py` |
| Script (Mac dev) | `~/workspace/jellyfin-deployment/scripts/organize-media.py` |
| Skill (git) | `jellyfin-deployment/.claude/skills/process-media-downloads/` (project skill — picked up when `claude` runs inside the repo) |
| Skill (optional, any dir) | `~/.claude/skills/process-media-downloads` → symlink to the git copy |

## Never do without human approval

- `--apply` (moves are not undoable; script refuses overwrites but still destructive)
- Deleting files in `media/`
- Removing torrents from Transmission **before** apply succeeds (data loss risk)
- `git commit` / `git push` (unless user explicitly asks)

Post-apply cleanup in `completed/` and Transmission removal **is part of the approved workflow** — run it automatically after a successful apply (Phase 7).

## Session workflow (in order)

```
- [ ] Phase 1: Inventory completed downloads
- [ ] Phase 2: Script up to date (pull / sync)
- [ ] Phase 3: Dry-run + save plan
- [ ] Phase 4: Review plan with human
- [ ] Phase 5: Script fixes (if unclassified / wrong targets)
- [ ] Phase 6: Apply (human says go)
- [ ] Phase 7: Post-apply cleanup (Transmission + leftovers, Jellyfin rescan)
```

### Phase 1 — Inventory

On ThinkPad, list what arrived:

```bash
find ~/stuff/downloads/completed -type f \( -iname "*.mkv" -o -iname "*.mp4" -o -iname "*.avi" -o -iname "*.m4v" -o -iname "*.srt" -o -iname "*.m4b" -o -iname "*.mp3" -o -iname "*.m4a" -o -iname "*.flac" -o -iname "*.aac" \) -print | head -200
du -sh ~/stuff/downloads/completed/* 2>/dev/null | sort -hr | head -30
ls -la ~/stuff/downloads/completed/
```

Summarize for the human: folder names, video count, audiobook count, anything that looks non-media (archives, nfo-only, samples). Note if folders are `root:root` (Transmission missing `PUID`/`PGID` — see [reference.md](reference.md)).

### Phase 2 — Script up to date

**Local mode (ThinkPad):** check the checkout is clean and current before dry-run:

```bash
cd ~/homelab/jellyfin-deployment && git status --short && git fetch -q origin && git log --oneline -1 HEAD && git log --oneline HEAD..origin/main
```

- Behind `origin/main` and clean → `git pull --ff-only origin main`.
- Uncommitted changes to `organize-media.py` → leftover from an earlier session (or an old `scp` from the Mac). Show the human `git diff --stat` and ask: keep (and commit later) or discard. Do not pull over them.

**Remote mode (Mac):** if `organize-media.py` was edited on the Mac, deploy before dry-run:

```bash
cd ~/workspace/home-server
./scripts/pull-on-thinkpad.sh main jellyfin-deployment   # after push, if committed
# or one-off (leaves the ThinkPad checkout dirty — commit and pull soon after):
scp ~/workspace/jellyfin-deployment/scripts/organize-media.py \
  maz@192.168.63.2:~/homelab/jellyfin-deployment/scripts/
```

Confirm the script runs:

```bash
python3 ~/homelab/jellyfin-deployment/scripts/organize-media.py --help | head -5
```

### Phase 3 — Dry-run

**Always dry-run first.** Source = completed; destinations = video + audiobook libraries:

```bash
python3 ~/homelab/jellyfin-deployment/scripts/organize-media.py \
  ~/stuff/downloads/completed \
  --output ~/stuff/media \
  --audiobooks-output ~/stuff/audiobooks \
  --save-plan ~/stuff/downloads/completed-plan.json \
  2>&1 | tee ~/stuff/downloads/completed-dry-run.log
```

In local mode, read the plan and log directly. In remote mode, copy them to the Mac if helpful:

```bash
scp maz@192.168.63.2:~/stuff/downloads/completed-plan.json /tmp/
scp maz@192.168.63.2:~/stuff/downloads/completed-dry-run.log /tmp/
```

### Phase 4 — Review plan with human

Present using [reference.md](reference.md) **Dry-run summary** template. Highlight:

- **Conflicts** (must be 0 before apply — two sources want same destination)
- **Unclassified** (needs manual decision or script rule)
- **Skipped** (samples/junk — removed in Phase 7 with torrent cleanup)
- Representative moves (show → season → filename; audiobook → Author/Book)

**Stop and wait** for explicit human approval or change requests. Do not suggest apply until conflicts = 0 and unclassified are resolved or explicitly accepted as manual follow-up.

### Phase 5 — Script fixes

When dry-run shows parse gaps, edit `scripts/organize-media.py` — in local mode, directly in `~/homelab/jellyfin-deployment`; in remote mode, on the Mac (then Phase 2 sync):

| Change | Where |
|--------|--------|
| New release naming pattern | `_EPISODE_PATTERNS` in `organize-media.py` |
| Show folder consolidation | `canonicalize_show_metadata()` |
| Special title extraction | `parse_tv_file()` branch |
| Movie / extras edge case | `parse_movie_file()` / `parse_tv_extras_file()` |
| Audiobook parse gap | `parse_audiobook_from_label()` / `parse_audiobook_release()` |

Conventions (from `scripts/README.md`):

- Standard library only; Python 3.10+
- One concern per diff; patterns ordered most-specific first
- Dry-run default; no silent overwrites

Test without ThinkPad files:

```bash
cd ~/homelab/jellyfin-deployment   # Mac: ~/workspace/jellyfin-deployment
# Add representative paths to a snippet file (outside the repo, e.g. /tmp/paths.txt), then:
python3 scripts/simulate-from-paths.py /tmp/paths.txt
```

After fixes: re-run Phase 3 → Phase 4 (remote mode: Phase 2 sync first). Human commits when satisfied (agent does not commit unless asked).

**Local mode — don't leave the ThinkPad checkout dirty.** At the end of the session, if `organize-media.py` changed, tell the human the diff is uncommitted and remind them: commit and push from `~/homelab/jellyfin-deployment` (they write the message), then `git pull` on the Mac before editing there. An uncommitted edit on the ThinkPad makes the next `pull-on-thinkpad.sh` fail.

### Phase 6 — Apply

Only after human approval.

If completed folders are `root:root`, ask the human to fix ownership before apply (needs their sudo password), or set `PUID`/`PGID` on Transmission — see reference:

```bash
sudo chown -R maz:maz ~/stuff/downloads/completed/
```

Apply:

```bash
python3 ~/homelab/jellyfin-deployment/scripts/organize-media.py \
  ~/stuff/downloads/completed \
  --output ~/stuff/media \
  --audiobooks-output ~/stuff/audiobooks \
  --apply \
  --cleanup-empty \
  2>&1 | tee ~/stuff/downloads/completed-apply.log
```

On failure (`FileExistsError`, `OSError`): stop, show log, do not retry apply without human decision. If a cross-filesystem copy succeeded but source unlink failed, remove the duplicate source and re-run apply for remaining items.

### Phase 7 — Post-apply (always run after successful apply)

**1. Remove processed torrents from Transmission** (and delete leftover data in `completed/`):

Map apply log / inventory folder names to torrent IDs, then remove:

```bash
docker exec transmission-vpn transmission-remote -l
# Remove by ID (comma-separated). --remove-and-delete drops torrent + data on disk.
docker exec transmission-vpn transmission-remote -t {ids} --remove-and-delete
```

This clears `.nfo`, `Screens/`, and empty release folders left after video moves.

**2. Verify `completed/` is clean:**

```bash
find ~/stuff/downloads/completed -type f \( -iname "*.mkv" -o -iname "*.mp4" \) | wc -l
ls -la ~/stuff/downloads/completed/
```

Non-zero video count means unclassified items or partial apply failure.

**3. Rescan Jellyfin** (scans every library, so both `/media` and `/audiobooks`):

```bash
~/homelab/jellyfin-deployment/scripts/jellyfin-rescan.sh --wait
```

Part of the approved workflow — run it automatically after Transmission cleanup. A scan only reads the libraries (they're mounted read-only in the container) and is safe to repeat.

- `JELLYFIN_API_KEY not set` (exit 2) → tell the human to create a key in Jellyfin (Dashboard → API Keys) and add `JELLYFIN_API_KEY=…` to `~/homelab/jellyfin-deployment/.env.prod` themselves. Never write to `.env.prod` and never ask them to paste the key into chat. Until then, ask them to scan both libraries in the UI.
- HTTP 401/403 → key revoked or mistyped; same fix.
- When it finishes, tell the human the new items should show up in Jellyfin, and mention any show folders that were consolidated (old duplicate entries may need removing in the UI).

## In-place library tidy (optional)

Separate from new downloads — reorganize existing `~/stuff/media` without touching completed:

```bash
python3 ~/homelab/jellyfin-deployment/scripts/organize-media.py ~/stuff/media
python3 ~/homelab/jellyfin-deployment/scripts/organize-media.py ~/stuff/media --apply --cleanup-empty
```

Same dry-run → approve → apply gate applies. No Transmission cleanup (source is the library, not completed). Do run `jellyfin-rescan.sh --wait` after a successful apply.

## Standard user prompt

> Process my completed downloads for Jellyfin using the **process-media-downloads** skill. On the ThinkPad, inventory `~/stuff/downloads/completed`, dry-run `organize-media.py` into `~/stuff/media` and `~/stuff/audiobooks`, walk me through the plan, and only apply after I approve. Update the normalization script if anything is unclassified.

## Additional resources

- [reference.md](reference.md) — output templates, decision tree, Transmission cleanup, troubleshooting
- `scripts/README.md` in the repo — full script documentation
