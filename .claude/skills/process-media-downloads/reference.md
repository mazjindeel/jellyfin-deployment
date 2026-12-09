# Process media downloads — reference

Commands here are written for the Mac (remote mode, `ssh maz@192.168.63.2 '…'`). **On the ThinkPad, drop the `ssh … '…'` wrapper** and run the inner command directly; use `~/homelab/jellyfin-deployment` wherever `~/workspace/jellyfin-deployment` appears.

## ThinkPad layout

| Path | Role |
|------|------|
| `~/stuff/downloads/completed/` | Transmission finished torrents (source for this workflow) |
| `~/stuff/downloads/incomplete/` | Active downloads — do not organize |
| `~/stuff/downloads/watch/` | Watch folder — do not organize |
| `~/stuff/media/` | Jellyfin video library root (container `/media`) |
| `~/stuff/audiobooks/` | Jellyfin audiobook library root (container `/audiobooks`) |
| `~/homelab/jellyfin-deployment/` | Deployment repo (script lives here) |
| `transmission-vpn` container | Transmission + VPN; RPC on port 9091 |

Transmission maps `~/stuff/downloads/` → container `/data`. Completed and media are intentionally separate.

## Dry-run summary template

Use this when presenting Phase 4 results:

```markdown
### Completed downloads dry-run

**Source:** `~/stuff/downloads/completed`
**Video destination:** `~/stuff/media`
**Audiobook destination:** `~/stuff/audiobooks`
**Script:** `organize-media.py` @ `{sha or mtime}`

| Metric | Count |
|--------|------:|
| Video moves | {N} |
| Subtitle moves | {N} |
| Audiobook moves | {N} |
| Cover moves | {N} |
| Conflicts | {N} ⚠️ must be 0 |
| Skipped | {N} |
| Unclassified | {N} |

#### Sample video moves
- `{source}` → `{dest}` ({reason})
- …

#### Sample audiobook moves
- `{release}` → `{Author}/{Book}/` ({reason})
- …

#### Unclassified (needs decision)
- `{path}` — suggest: {manual move / new pattern / skip}

#### Skipped (junk — removed in Phase 7 with torrent cleanup)
- `{path}` ({reason})

**Human decision:** [ ] approve apply [ ] fix script first [ ] handle unclassified manually [ ] abort
```

## Decision tree

```
Inventory completed/
       │
       ▼
Dry-run (--output ~/stuff/media --audiobooks-output ~/stuff/audiobooks)
       │
       ├── conflicts > 0 ──► STOP — show conflicting paths; human resolves duplicates manually
       │
       ├── unclassified > 0 ──► Edit organize-media.py OR human accepts manual follow-up
       │         │
       │         └── re dry-run
       │
       └── human approves ──► --apply --cleanup-empty
                 │
                 ├── remove torrents (--remove-and-delete)
                 │
                 └── jellyfin-rescan.sh --wait (scans /media + /audiobooks)
```

## Transmission cleanup (Phase 7)

After a successful apply, **always** remove the processed torrents. Videos are in `~/stuff/media`, audiobooks in `~/stuff/audiobooks`; leftover `.nfo`, `Screens/`, and empty folders stay in `completed/` until the torrent is removed.

```bash
# List torrents
ssh maz@192.168.63.2 'docker exec transmission-vpn transmission-remote -l'

# Remove by ID — deletes torrent entry AND data under completed/
ssh maz@192.168.63.2 'docker exec transmission-vpn transmission-remote -t 1,2,3 --remove-and-delete'
```

Match torrent names to the folders from the apply log. Do **not** remove torrents before apply completes (you would delete files that were not yet moved to the library).

## Root-owned downloads (Transmission)

**Symptom:** `completed/` folders owned by `root:root`; `--apply` fails with `Permission denied` or leaves duplicate files after cross-filesystem copy.

**Cause:** `transmission-vpn` running without `PUID`/`PGID` (container defaults to root).

**Fix (persistent):** in `~/homelab/vpn-transmission-deployment/.env.prod`:

```
PUID=1000
PGID=1000
```

Recreate:

```bash
cd ~/homelab/vpn-transmission-deployment
docker compose -f docker-compose.prod.yml --env-file .env.prod up -d --force-recreate
docker exec transmission-vpn id   # expect uid=1000(maz), not uid=0(root)
```

**Fix (one-off before apply):** `sudo chown -R maz:maz ~/stuff/downloads/completed/`

Repo: `vpn-transmission-deployment` — see its README for deploy details.

## Common unclassified causes

| Symptom | Likely fix |
|---------|------------|
| Movie with no year in name | Add year pattern or manual folder name |
| Miniseries without SxxEyy | Add `_EPISODE_PATTERNS` entry or `parse_tv_file` branch |
| Wrong show folder | `canonicalize_show_metadata()` rule |
| File under `Extras/` without episode code | `parse_tv_extras_file()` → Season 00 |
| Audiobook with unparseable release name | `parse_audiobook_from_label()` rule or manual move |
| Duplicate rips same episode | Manual — script does not dedupe |

## Troubleshooting

### `FileExistsError` on apply

Destination already exists in `~/stuff/media`. Options (human chooses):

1. Remove/rename the existing file in media
2. Remove duplicate from completed
3. Skip that item manually

Script never overwrites.

### Partial apply (copy succeeded, unlink failed)

Cross-device `shutil.move` copies then deletes source. If source is root-owned, destination may exist while source remains. Remove duplicate source, fix ownership, re-run apply for remaining items.

### Script on ThinkPad stale vs dev

On the ThinkPad: `cd ~/homelab/jellyfin-deployment && git status --short && git fetch -q && git log --oneline HEAD..origin/main`.

From the Mac:

```bash
ssh maz@192.168.63.2 'cat ~/homelab/jellyfin-deployment/scripts/organize-media.py' | diff - ~/workspace/jellyfin-deployment/scripts/organize-media.py
```

Sync via `pull-on-thinkpad.sh` (preferred) or `scp` before dry-run.

### Test pattern locally

```bash
cd ~/workspace/jellyfin-deployment
# Paths must be RELATIVE to the source root (the simulator prefixes /MEDIA_ROOT; absolute paths crash it)
printf '%s\n' \
  'Show.Name.S01E01.x265/Show.Name.S01E01.x265.mkv' \
  > /tmp/test-paths.txt
python3 scripts/simulate-from-paths.py /tmp/test-paths.txt
```

### Regenerate full-library regression (optional)

When the on-disk library changes materially (on the ThinkPad: `find ~/stuff/media -print | sort > /tmp/final_list.txt` and point the simulator at that — don't write into the repo checkout):

```bash
ssh maz@192.168.63.2 'find ~/stuff/media -print | sort' > ~/workspace/jellyfin-deployment/final_list.txt
cd ~/workspace/jellyfin-deployment
python3 scripts/simulate-from-paths.py final_list.txt --save-plan /tmp/full-plan.json
```

Expect 0 conflicts before recommending in-place `--apply` on the full library.

## Jellyfin after apply

1. `scripts/jellyfin-rescan.sh --wait` on the ThinkPad. It calls `POST /Library/Refresh` on `http://127.0.0.1:8096`, which scans every library, then polls the "Scan Media Library" scheduled task until it's idle. From the Mac: `ssh maz@192.168.63.2 '~/homelab/jellyfin-deployment/scripts/jellyfin-rescan.sh --wait'`.
   - Needs `JELLYFIN_API_KEY` in `~/homelab/jellyfin-deployment/.env.prod` (gitignored, rsync-excluded). Create the key in Jellyfin: Dashboard → API Keys → +. The human adds it to the file.
   - Fallback without a key: Dashboard → Libraries → scan `/media` and `/audiobooks`.
2. If show folders were consolidated, old duplicate entries may need removal in Jellyfin UI
4. Metadata/posters are **not** handled by the script — fix in Jellyfin if needed

## Skill setup

The skill is a **project skill**: Claude Code finds it automatically when started inside the repo (`cd ~/homelab/jellyfin-deployment && claude` on the ThinkPad, `~/workspace/jellyfin-deployment` on the Mac). That also loads the repo's `CLAUDE.md`.

Optional — make it available from any directory with a symlink:

```bash
mkdir -p ~/.claude/skills
# ThinkPad
ln -sfn ~/homelab/jellyfin-deployment/.claude/skills/process-media-downloads ~/.claude/skills/process-media-downloads
# Mac
ln -sfn ~/workspace/jellyfin-deployment/.claude/skills/process-media-downloads ~/.claude/skills/process-media-downloads
```

### ThinkPad: Claude Code over SSH

1. Install: `curl -fsSL https://claude.ai/install.sh | bash` (native installer, no Node needed; installs to `~/.local/bin/claude`). Make sure `~/.local/bin` is on `PATH`.
2. First run: `cd ~/homelab/jellyfin-deployment && claude`. Login prints a URL — open it in any browser (phone/Mac), sign in, paste the code back into the SSH session.
3. Rescan API key (once): Jellyfin Dashboard → API Keys → + → name it `claude-rescan`, then add `JELLYFIN_API_KEY=<key>` to `~/homelab/jellyfin-deployment/.env.prod` (e.g. with `nano`).
4. Run in `tmux` so a dropped SSH connection doesn't kill a session mid-apply: `tmux new -s media` (reattach: `tmux attach -t media`).
5. Committing from the ThinkPad needs a git identity once: `git config --global user.name …` / `user.email …`.
