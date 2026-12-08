# jellyfin-deployment

Jellyfin media server (LAN/VPN only) on the ThinkPad homelab. Shared infra and the hard rules for
deploying live in `../home-server/CLAUDE.md` — follow them here too (I write commit messages; never
overwrite `.env.prod`; ask before deploys).

## organize-media.py

`scripts/organize-media.py` normalizes completed downloads into `~/stuff/media` and `~/stuff/audiobooks`
on the ThinkPad. Full docs: `scripts/README.md`. Workflow: `/process-media-downloads`.

This repo is checked out both on the Mac (`~/workspace/jellyfin-deployment`) and on the ThinkPad
(`~/homelab/jellyfin-deployment`), and Claude Code may run in either. On the ThinkPad, run commands
locally (no `ssh`), and don't leave uncommitted edits behind — they block `pull-on-thinkpad.sh`.

- Standard library only, Python 3.10+.
- Dry-run is the default; never silently overwrite. `--apply` only after I approve the dry-run plan.
- One concern per diff; episode patterns ordered most-specific first.
- Test parser changes locally without the ThinkPad: `python3 scripts/simulate-from-paths.py paths.txt`.
