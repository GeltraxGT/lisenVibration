#!/usr/bin/env python3
"""Push Lisen to GeltraxGT/lisenVibration via the GitHub API.

Plain `git push` cannot work for GeltraxGT (the token surrogate is only
swapped for api.github.com, so github.com rejects it and git prompts for
a username). This pushes the working tree state instead:

* If the remote is empty, it seeds `main` with README.md through the
  Contents API (the Git Data API refuses blobs/trees in an empty repo),
  then pushes the full tree as a second commit.
* Otherwise it compares local blob SHAs against the remote tree and
  sends only changed/new/deleted entries, then creates one commit on
  top of remote main and moves the ref.

Usage: python3 scripts/push-to-github.py "commit message"
"""
import base64
import subprocess
import sys

sys.path.insert(0, "/home/hatch/workspace/custom-connectors/custom.github-geltraxgt/bin")
from backfill import AUTHOR, api  # noqa: E402

OWNER = "GeltraxGT"
REPO = "lisenVibration"
LOCAL = "/home/hatch/workspace/Lisen"


def git(*args, binary=False):
    out = subprocess.run(
        ["git", "-C", LOCAL, *args], capture_output=True, check=True
    ).stdout
    return out if binary else out.decode()


def remote_tree():
    """(commit_sha, {path: blob_sha}) for remote main, or None if empty."""
    try:
        ref = api("GET", f"/repos/{OWNER}/{REPO}/git/ref/heads/main")
    except RuntimeError as e:
        if "HTTP 409" in str(e) or "Git Repository is empty" in str(e):
            return None
        raise
    commit = api("GET", f"/repos/{OWNER}/{REPO}/git/commits/{ref['object']['sha']}")
    tree = api(
        "GET",
        f"/repos/{OWNER}/{REPO}/git/trees/{commit['tree']['sha']}?recursive=1",
    )
    return ref["object"]["sha"], {
        item["path"]: item["sha"] for item in tree["tree"] if item["type"] == "blob"
    }


def seed_empty_repo(message):
    """Create main in an empty repo with README.md via the Contents API."""
    with open(f"{LOCAL}/README.md", "rb") as f:
        content = base64.b64encode(f.read()).decode()
    created = api("PUT", f"/repos/{OWNER}/{REPO}/contents/README.md", {
        "message": message,
        "content": content,
        "branch": "main",
        "author": AUTHOR,
        "committer": AUTHOR,
    })
    sha = created["commit"]["sha"]
    print(f"seeded main with README.md -> {sha[:7]}")
    return sha


def main():
    message = sys.argv[1] if len(sys.argv) > 1 else "Update Lisen"
    remote = remote_tree()
    if remote is None:
        parent_sha = seed_empty_repo(message)
        remote = remote_tree()
        assert remote is not None
        parent_sha, remote_blobs = remote
    else:
        parent_sha, remote_blobs = remote

    # Local staged blob SHAs (git hashes content the same way GitHub does).
    local = {}
    for line in git("ls-files", "-s").splitlines():
        # "<mode> <sha> <stage>\t<path>"
        meta, path = line.split("\t")
        mode, sha, _stage = meta.split()
        local[path] = (mode, sha)

    entries = []
    for path, (mode, sha) in sorted(local.items()):
        if remote_blobs.get(path) == sha:
            continue
        content = git("show", f"HEAD:{path}", binary=True)
        blob = api("POST", f"/repos/{OWNER}/{REPO}/git/blobs", {
            "content": base64.b64encode(content).decode(),
            "encoding": "base64",
        })
        entries.append({
            "path": path, "mode": mode, "type": "blob", "sha": blob["sha"],
        })
    for path in sorted(set(remote_blobs) - set(local)):
        entries.append({"path": path, "mode": "100644", "type": "blob", "sha": None})

    if not entries:
        print("remote main already matches local HEAD — nothing to push")
        return

    base_tree = api("GET", f"/repos/{OWNER}/{REPO}/git/commits/{parent_sha}")["tree"]["sha"]
    tree = api("POST", f"/repos/{OWNER}/{REPO}/git/trees", {
        "base_tree": base_tree, "tree": entries,
    })
    commit = api("POST", f"/repos/{OWNER}/{REPO}/git/commits", {
        "message": message, "tree": tree["sha"], "parents": [parent_sha],
        "author": AUTHOR, "committer": AUTHOR,
    })
    api("PATCH", f"/repos/{OWNER}/{REPO}/git/refs/heads/main", {
        "sha": commit["sha"],
    })
    print(f"pushed {len(entries)} changed entries -> {commit['sha']}")


if __name__ == "__main__":
    main()
