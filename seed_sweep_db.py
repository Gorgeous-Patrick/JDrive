#!/usr/bin/env python3
"""Seed JDrive's sweep dataset through the public Jac HTTP API.

The script talks to a running JDrive server and uses only the existing public
walkers:

  * GetRoot
  * ListFolder
  * NewFolder
  * TrashFolder
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from collections import deque
from pathlib import Path
from typing import Any

import requests


def _url(base_url: str, path: str) -> str:
    return f"http://{base_url.rstrip('/')}{path}"


def wait_for_server(base_url: str, timeout: float = 60.0) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            resp = requests.get(_url(base_url, "/docs"), timeout=2)
            if resp.status_code < 500:
                return
        except requests.RequestException:
            pass
        time.sleep(0.5)
    raise RuntimeError(f"server at {base_url} did not become ready")


def reports(resp: requests.Response) -> list[Any]:
    try:
        data = resp.json()
    except ValueError as exc:
        raise RuntimeError(f"non-JSON response {resp.status_code}: {resp.text[:300]}") from exc
    if not resp.ok:
        raise RuntimeError(f"HTTP {resp.status_code}: {data}")
    return data.get("data", {}).get("reports") or []


class Client:
    def __init__(self, base_url: str, username: str, password: str) -> None:
        self.base_url = base_url
        self.username = username
        self.password = password
        self.session = requests.Session()
        self.token = ""

    def register(self) -> None:
        self.session.post(
            _url(self.base_url, "/user/register"),
            json={
                "identities": [{"type": "username", "value": self.username}],
                "credential": {"type": "password", "password": self.password},
            },
            timeout=30,
        )

    def login(self) -> None:
        resp = self.session.post(
            _url(self.base_url, "/user/login"),
            json={
                "identity": {"type": "username", "value": self.username},
                "credential": {"type": "password", "password": self.password},
            },
            timeout=30,
        )
        data = resp.json()
        if not resp.ok:
            raise RuntimeError(f"login failed: HTTP {resp.status_code}: {data}")
        self.token = data["data"]["token"]

    def call(self, walker: str, body: dict[str, Any], anchor_id: str = "") -> list[Any]:
        path = f"/walker/{walker}" + (f"/{anchor_id}" if anchor_id else "")
        resp = self.session.post(
            _url(self.base_url, path),
            json=body,
            headers={"Authorization": f"Bearer {self.token}"},
            timeout=60,
        )
        return reports(resp)

    def root_folder(self) -> dict[str, Any]:
        reps = self.call("GetRoot", {})
        if not reps:
            raise RuntimeError("GetRoot returned no report")
        return reps[0]

    def list_folder(self, folder_id: str) -> dict[str, Any]:
        reps = self.call("ListFolder", {}, folder_id)
        if not reps:
            raise RuntimeError(f"ListFolder({folder_id}) returned no report")
        return reps[0]

    def new_folder(self, parent_id: str, name: str) -> str:
        reps = self.call("NewFolder", {"name": name}, parent_id)
        if not reps or not reps[0].get("id"):
            raise RuntimeError(f"NewFolder({name}) returned no id: {reps}")
        return str(reps[0]["id"])

    def trash_folder(self, folder_id: str) -> None:
        reps = self.call("TrashFolder", {}, folder_id)
        if not reps or not reps[0].get("id"):
            raise RuntimeError(f"TrashFolder({folder_id}) returned no id: {reps}")


def create_branch(
    client: Client,
    parent_id: str,
    root_name: str,
    depth: int,
    branching: int,
    progress_label: str,
) -> list[str]:
    if depth < 1:
        return []
    root_id = client.new_folder(parent_id, root_name)
    ids = [root_id]
    queue: deque[tuple[str, str, int]] = deque([(root_id, root_name, 1)])
    while queue:
        folder_id, prefix, level = queue.popleft()
        if level >= depth:
            continue
        for idx in range(branching):
            child_name = f"{prefix}-{idx:02d}"
            child_id = client.new_folder(folder_id, child_name)
            ids.append(child_id)
            queue.append((child_id, child_name, level + 1))
            if len(ids) % 100 == 0:
                print(f"  {progress_label}: created {len(ids)} folders", flush=True)
    return ids


def create_benchmark_root(
    client: Client,
    parent_id: str,
    name: str,
    visible_depth: int,
    visible_branching: int,
    hidden_depth: int,
    hidden_branching: int,
) -> dict[str, Any]:
    """Create one independent VisibleFolderTree benchmark root.

    Each root has one visible subtree and one same-shaped trashed subtree.
    Starting the measured walker at the benchmark root makes sibling roots
    disjoint training requests for pooled history predictors.
    """
    root_id = client.new_folder(parent_id, name)
    print(f"{name}: root {root_id}")

    print(f"{name}: creating visible branch")
    visible_ids = create_branch(
        client,
        root_id,
        f"{name}-visible",
        visible_depth,
        visible_branching,
        f"{name}/visible",
    )

    print(f"{name}: creating hidden branch")
    hidden_ids = create_branch(
        client,
        root_id,
        f"{name}-hidden",
        hidden_depth,
        hidden_branching,
        f"{name}/hidden",
    )

    print(f"{name}: marking hidden branch trashed")
    for idx, folder_id in enumerate(hidden_ids, start=1):
        client.trash_folder(folder_id)
        if idx % 100 == 0:
            print(f"  {name}/hidden: trashed {idx} folders", flush=True)

    return {
        "root_id": root_id,
        "visible_folders": len(visible_ids),
        "hidden_folders": len(hidden_ids),
        "expected_visible_entries": 1 + len(visible_ids),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Seed JDrive for TTG sweep tests")
    parser.add_argument("--base-url", default=os.environ.get("BASE_URL", "localhost:8000"))
    parser.add_argument("--username", default=os.environ.get("TEST_USER", "sweep_user"))
    parser.add_argument("--password", default=os.environ.get("TEST_PASSWORD", "password"))
    parser.add_argument("--users", type=int, default=int(os.environ.get("SWEEP_SEED_USERS", "1")))
    parser.add_argument("--visible-depth", type=int, default=int(os.environ.get("SWEEP_SEED_VISIBLE_DEPTH", "5")))
    parser.add_argument("--visible-branching", type=int, default=int(os.environ.get("SWEEP_SEED_VISIBLE_BRANCHING", "4")))
    parser.add_argument("--hidden-depth", type=int, default=int(os.environ.get("SWEEP_SEED_HIDDEN_DEPTH", "5")))
    parser.add_argument("--hidden-branching", type=int, default=int(os.environ.get("SWEEP_SEED_HIDDEN_BRANCHING", "4")))
    parser.add_argument("--train-roots", type=int, default=int(os.environ.get("SWEEP_SEED_TRAIN_ROOTS", "10")))
    parser.add_argument("--out", default=os.environ.get("SWEEP_SEED_FILE", "sweep_seed.json"))
    args = parser.parse_args()

    wait_for_server(args.base_url)
    if args.users < 1:
        raise ValueError("--users must be at least 1")

    user_summaries: list[dict[str, Any]] = []
    training_roots: list[dict[str, Any]] = []
    for user_idx in range(args.users):
        username = args.username if args.users == 1 else f"{args.username}_{user_idx:04d}"
        print(f"=== Seeding user {user_idx + 1}/{args.users}: {username} ===", flush=True)
        client = Client(args.base_url, username, args.password)
        client.register()
        client.login()

        root = client.root_folder()
        root_id = str(root["id"])
        existing_names = {entry.get("name") for entry in client.list_folder(root_id).get("entries", [])}
        if "sweep-measured" in existing_names or "sweep-visible" in existing_names:
            raise RuntimeError(
                f"sweep benchmark data already exists for {username}. "
                "Start with a fresh DB or remove the old sweep dataset."
            )

        print(f"{username}: My Drive folder: {root_id}")
        measured = create_benchmark_root(
            client=client,
            parent_id=root_id,
            name="sweep-measured",
            visible_depth=args.visible_depth,
            visible_branching=args.visible_branching,
            hidden_depth=args.hidden_depth,
            hidden_branching=args.hidden_branching,
        )
        measured["username"] = username
        measured["container_root_id"] = root_id
        user_summaries.append(measured)

        if user_idx == 0:
            for idx in range(args.train_roots):
                training_roots.append(
                    create_benchmark_root(
                        client=client,
                        parent_id=root_id,
                        name=f"sweep-train-{idx:02d}",
                        visible_depth=args.visible_depth,
                        visible_branching=args.visible_branching,
                        hidden_depth=args.hidden_depth,
                        hidden_branching=args.hidden_branching,
                    )
                )

    measured = user_summaries[0]
    root_id = measured["container_root_id"]

    summary = {
        "root_id": measured["root_id"],
        "container_root_id": root_id,
        "username": args.username,
        "visible_folders": measured["visible_folders"],
        "hidden_folders": measured["hidden_folders"],
        "expected_visible_entries": measured["expected_visible_entries"],
        "training_roots": training_roots,
        "users": user_summaries,
        "seed_shape": {
            "users": args.users,
            "visible_depth": args.visible_depth,
            "visible_branching": args.visible_branching,
            "hidden_depth": args.hidden_depth,
            "hidden_branching": args.hidden_branching,
            "train_roots": args.train_roots,
        },
    }

    # Legacy keys kept above: older scripts only read root_id,
    # expected_visible_entries, visible_folders, and hidden_folders.
    Path(args.out).write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        raise SystemExit(1)
