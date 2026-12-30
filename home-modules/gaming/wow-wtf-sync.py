"""Sync World of Warcraft WTF configuration via a Git repository.

Maintains a shallow clone of the wow-config repo (default: ~/.local/share/wow-config)
and symlinks each WoW flavor's WTF directory (_<flavor>_/WTF -> wtf-<flavor>).

Commands:
  pull [flavor]   Commit crash leftovers, fetch origin, fast-forward or prompt on
                  divergence (--gui via Zenity or --cli in a terminal), and ensure
                  the WTF symlink. Choosing local/remote reconciles immediately and
                  saves the overwritten ref under refs/backups/.
  push            Commit local WTF changes and push to origin.
  status [flavor] Show repo status and WTF symlink targets.

Environment overrides:
  WOW_CONFIG_DIR, WOW_CONFIG_REPO, WOW_SHARED_PATH, WOW_DEFAULT_FLAVOR
"""
from __future__ import annotations

import argparse
from datetime import datetime
import html
import os
from pathlib import Path
import socket
import subprocess
import sys
from typing import NoReturn

DATA_HOME = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
REPO = Path(os.environ.get("WOW_CONFIG_DIR", DATA_HOME / "wow-config"))
REMOTE = os.environ.get("WOW_CONFIG_REPO", "seirl@koin.fr:wow-config")
WOW_DIR = Path(os.environ.get("WOW_SHARED_PATH", DATA_HOME / "wineprograms/World of Warcraft"))
DEFAULT_FLAVOR = os.environ.get("WOW_DEFAULT_FLAVOR", "retail")


def die(msg: str) -> NoReturn:
    print(f"Error: {msg}", file=sys.stderr)
    raise SystemExit(1)


def git(
    *args: str, capture: bool = False, check: bool = True
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(REPO), *args],
        text=True,
        capture_output=capture,
        check=check,
    )


def git_out(*args: str) -> str:
    return git(*args, capture=True, check=True).stdout.strip()


def commit_changes(label: str) -> None:
    git("add", "-A")
    if git("diff", "--cached", "--quiet", check=False).returncode != 0:
        git("commit", "-m", f"{socket.gethostname()}: {label}")


def ensure_symlink(flavor: str) -> None:
    repo_wtf = REPO / f"wtf-{flavor}"
    wtf_link = WOW_DIR / f"_{flavor}_" / "WTF"
    if not repo_wtf.is_dir():
        die(f"{repo_wtf} does not exist in {REPO}.")
    if wtf_link.exists() and not wtf_link.is_symlink():
        die(f"{wtf_link} is not a symlink; move or remove it first.")
    wtf_link.parent.mkdir(parents=True, exist_ok=True)
    if wtf_link.is_symlink():
        if wtf_link.readlink() == repo_wtf:
            return
        wtf_link.unlink()
    wtf_link.symlink_to(repo_wtf)


def prompt_divergence(mode: str, upstream: str, ahead: int, behind: int) -> str:
    date_fmt = "--date=format:%Y-%m-%d %H:%M"
    diff_raw = git("diff", "--stat", "--stat-width=80", "HEAD", upstream, capture=True).stdout.rstrip("\n")

    if mode == "gui":
        diff_lines = diff_raw.splitlines()
        if len(diff_lines) > 12:
            diff_lines = [*diff_lines[:10], "...", diff_lines[-1]]
        header = f"WTF has diverged from {upstream} ({ahead} local, {behind} remote)."
        text = html.escape(header)
        if diff_lines:
            text += f"\n\n<tt>{html.escape('\n'.join(diff_lines))}</tt>"
        height = 320 + 18 * len(diff_lines)

        res = subprocess.run(
            [
                "zenity", "--list", "--radiolist",
                "--title=WoW WTF Sync Conflict",
                f"--text={text}",
                "--ok-label=Confirm", "--cancel-label=Abort",
                "--width=860", f"--height={height}",
                "--column=", "--column=id", "--column=Side", "--column=Commit", "--column=Date",
                "--hide-column=2", "--print-column=2",
                "FALSE", "r", "Remote",
                git_out("log", "-1", "--format=%h %s", upstream),
                git_out("log", "-1", date_fmt, "--format=%cd (%cr)", upstream),
                "FALSE", "l", "Local",
                git_out("log", "-1", "--format=%h %s", "HEAD"),
                git_out("log", "-1", date_fmt, "--format=%cd (%cr)", "HEAD"),
            ],
            text=True,
            capture_output=True,
        )
        return res.stdout.strip() if res.returncode == 0 else "a"

    print(f"WTF has diverged from {upstream} ({ahead} local, {behind} remote):", file=sys.stderr)
    print(git_out("log", "-1", date_fmt, "--format=  Local  (%h): %s (%cd, %cr)", "HEAD"), file=sys.stderr)
    print(git_out("log", "-1", date_fmt, "--format=  Remote (%h): %s (%cd, %cr)", upstream), file=sys.stderr)
    if diff_raw:
        print(f"\n{diff_raw}\n", file=sys.stderr)

    prompt = f"Choose: [r]emote (reset to {upstream}), [l]ocal (force-push to {upstream}), [a]bort: "
    while True:
        try:
            choice = input(prompt).strip().lower()
        except EOFError:
            print(file=sys.stderr)
            return "a"
        if choice in ("r", "l", "a"):
            return choice
        print("Please enter r, l, or a.", file=sys.stderr)


def reconcile_divergence(mode: str, branch: str, upstream: str, ahead: int, behind: int) -> None:
    choice = prompt_divergence(mode, upstream, ahead, behind)
    ts = datetime.now().strftime("%Y%m%d-%H%M%S")
    if choice == "r":
        backup_ref = f"refs/backups/local-{socket.gethostname()}-{ts}"
        git("update-ref", backup_ref, "HEAD")
        git("reset", "--hard", upstream)
        print(f"Saved previous local HEAD to {backup_ref} and reset to {upstream}.")
    elif choice == "l":
        backup_ref = f"refs/backups/remote-{ts}"
        git("update-ref", backup_ref, upstream)
        if git("push", "--force-with-lease", "origin", branch, check=False).returncode != 0:
            die(f"git push --force-with-lease failed; resolve manually in {REPO}.")
        print(f"Saved previous {upstream} to {backup_ref} and force-pushed local HEAD.")
    else:
        print("Aborted.", file=sys.stderr)
        raise SystemExit(1)


def cmd_pull(flavor: str, mode: str) -> None:
    if mode != "gui" and not sys.stdin.isatty():
        die("CLI mode requires a TTY for conflict prompts; run in a terminal or pass --gui.")

    if not (REPO / ".git").is_dir():
        REPO.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "clone", "--depth", "1", REMOTE, str(REPO)], check=True)

    branch = git_out("symbolic-ref", "--short", "HEAD")
    upstream = f"origin/{branch}"
    commit_changes("recovered")

    if git("fetch", "origin", check=False).returncode != 0:
        print("Warning: git fetch failed (offline?); continuing with local WTF state.", file=sys.stderr)
        ensure_symlink(flavor)
        return

    ahead, behind = map(int, git_out("rev-list", "--left-right", "--count", f"HEAD...{upstream}").split())

    if ahead == 0 and behind == 0:
        print(f"WTF is up to date with {upstream}.")
    elif ahead == 0:
        git("merge", "--ff-only", upstream)
    elif behind == 0:
        print(f"Local WTF is {ahead} commit(s) ahead of {upstream}; keeping local state.")
    else:
        reconcile_divergence(mode, branch, upstream, ahead, behind)

    ensure_symlink(flavor)


def cmd_push(mode: str) -> None:
    if not (REPO / ".git").is_dir():
        die(f"{REPO} is not initialized; run 'wow-wtf-sync pull' first.")

    branch = git_out("symbolic-ref", "--short", "HEAD")
    upstream = f"origin/{branch}"
    commit_changes("sync")

    if int(git_out("rev-list", "--count", f"{upstream}..HEAD")) == 0:
        print("WTF has no new changes to push.")
        return

    if git("push", "origin", branch, check=False).returncode == 0:
        return

    if git("fetch", "origin", check=False).returncode != 0:
        print(f"Warning: git push failed (offline?); changes are committed locally in {REPO}.", file=sys.stderr)
        raise SystemExit(1)

    ahead, behind = map(int, git_out("rev-list", "--left-right", "--count", f"HEAD...{upstream}").split())
    if ahead == 0 and behind > 0:
        git("merge", "--ff-only", upstream)
        return
    if behind > 0:
        if mode != "gui" and not sys.stdin.isatty():
            die(f"WTF diverged and stdin is not a TTY; changes are committed locally in {REPO}. Run in a terminal or pass --gui.")
        reconcile_divergence(mode, branch, upstream, ahead, behind)
        return

    print(f"Warning: git push failed; changes are committed locally in {REPO}.", file=sys.stderr)
    raise SystemExit(1)


def cmd_status(flavor: str | None) -> None:
    print(f"Repo: {REPO}")
    if flavor:
        flavors = [flavor]
    else:
        flavors = sorted(
            p.name.removeprefix("wtf-")
            for p in REPO.glob("wtf-*")
            if p.is_dir()
        ) or [DEFAULT_FLAVOR]

    for f in flavors:
        link = WOW_DIR / f"_{f}_" / "WTF"
        target = str(link.readlink()) if link.is_symlink() else "(not a symlink)"
        print(f"Symlink ({f}): {link} -> {target}")

    if (REPO / ".git").is_dir():
        git("status", "--short", "--branch")
    else:
        print("Repo not cloned yet.")


def add_mode_flags(parser: argparse.ArgumentParser, default: str | object) -> None:
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--gui", action="store_const", const="gui", dest="mode", default=default)
    group.add_argument("--cli", action="store_const", const="cli", dest="mode", default=default)


def main() -> None:
    parser = argparse.ArgumentParser(prog="wow-wtf-sync")
    add_mode_flags(parser, default="cli")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_pull = sub.add_parser("pull", help="Pull remote WTF changes and ensure symlink")
    add_mode_flags(p_pull, default=argparse.SUPPRESS)
    p_pull.add_argument("flavor", nargs="?", default=DEFAULT_FLAVOR)

    p_push = sub.add_parser("push", help="Commit and push local WTF changes")
    add_mode_flags(p_push, default=argparse.SUPPRESS)

    p_status = sub.add_parser("status", help="Show repo and symlink status")
    p_status.add_argument("flavor", nargs="?", default=None)

    args = parser.parse_args()
    # Skip ~/.ssh/config and /etc/ssh/ssh_config (whose /nix/store targets appear
    # owned by nobody inside unprivileged bwrap sandboxes like Moonshine).
    os.environ.setdefault(
        "GIT_SSH_COMMAND",
        "ssh -F /dev/null -o AddKeysToAgent=yes -o ConnectTimeout=60 -o ServerAliveInterval=15",
    )

    if args.mode == "gui":
        if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
            die("--gui requires DISPLAY or WAYLAND_DISPLAY to be set.")
        os.environ.setdefault("SSH_ASKPASS_REQUIRE", "force")

    if args.cmd == "pull":
        cmd_pull(args.flavor, args.mode)
    elif args.cmd == "push":
        cmd_push(args.mode)
    elif args.cmd == "status":
        cmd_status(args.flavor)


if __name__ == "__main__":
    main()
