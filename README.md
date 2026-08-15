# JDrive

A Drive-like file store built on Jac's object-spatial graph — folders, files, and a
React client, served by `jac start`.

## Graph structure

One uniform `Contains` tree; ownership is implicit via each anchor's root.

```
Root ─Contains─► Drive ─Contains─► Folder("My Drive") ─Contains─► Folder ─►…
                                                        └Contains─► File
```

- **`Drive`** — per-user workspace anchor (kept distinct so a "Shared with me"
  view can hang off it later).
- **`Folder` / `File`** — the tree. `File` holds a `blob_key` = the storage path;
  the bytes live on the server via the `store()` builtin (LocalStorage, under
  `./blobs`), not in the graph.
- **Sharing is deferred** — the intended shape is a `SharedWith: (File|Folder) --> Root`
  edge plus native access grants. The schema is ready for it; enforcement is future work.

## Walker endpoints (`server.jac`)

| walker | spawned on | does |
|---|---|---|
| `GetRoot` | `Root` | ensure Drive + "My Drive"; report the root folder |
| `ListFolder` | a `Folder` id | report the folder's entries |
| `VisibleFolderTree` | a `Folder` id | recursively report visible folders only; runtime `trashed == False` predicate intentionally prevents fully static traversal prediction |
| `NewFolder` | a `Folder` id | create a subfolder |
| `TrashFolder` | a `Folder` id | mark a folder as trashed so folder listings and visible-tree traversal skip it |
| `Upload` | a `Folder` id | **multipart** `UploadFile` field → `store()` → new `File` |
| `Download` | a `File` id | read the blob, report `{name, mime, size, content_b64}` |

File upload uses Jac's native `has file: UploadFile;` multipart param (not
base64-in-JSON). The jac client's `spawn` only sends JSON, so the client posts
`FormData` directly via `XMLHttpRequest` for uploads; everything else uses `spawn`.

## Run

```bash
jac start           # serves the API + React client
# open http://localhost:8000/
```

CLI demo of the graph (no server): `jac run demo.jac`

TTG prefetcher exercise:

```bash
jac test --profile ttg tests/test_visible_folder_tree.jac
```

## Sweep benchmark

JDrive has an external sweep harness for `VisibleFolderTree`. The seeder starts
from a running Jac server and creates the dataset through HTTP walker requests:
`GetRoot`, `NewFolder`, and `TrashFolder`. The benchmark then exercises the
runtime-only `trashed` predicate without raw database writes.

```bash
SWEEP_RESEED=1 JAC_TRIALS=5 bash sweep_prefetch_limit.sh
```

The first run creates `jac_db.dump` plus `sweep_seed.json`; later runs restore
that dump for each trial. The harness writes `sweep_prefetch_limit.csv`,
`logs/`, and `profiles/`, matching the central `sweep_tool` parser. Its
Docker compose file uses `jdrive-mongodb` on host port `27018` and
`jdrive-redis` on host port `6380` so it does not disturb other local sweeps.

## Layout

- `server.jac` / `server.impl.jac` — nodes, edges, walkers (backend)
- `frontend.cl.jac` / `frontend.impl.jac` — the React client (auth + file browser)
- `global.css` — styles
- `main.jac` — entry: `include server;` (registers walkers) + serves the client `app`
- `demo.jac` — standalone `jac run` demo
- `seed_sweep_db.py` / `quick_run.sh` / `sweep_prefetch_limit.sh` — external
  TTG sweep harness
- `jac.toml` — project + serve + client npm deps

### Notes

- `main.jac` must `include server;` so the `/walker/*` endpoints are registered
  server-side; the client imports backend walkers through `sv import`.
- Persistence is local SQLite under `.jac/` (no external DB).
