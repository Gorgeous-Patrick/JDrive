"""JDrive backend - nodes, edges, and walker endpoints.

v1 (no auth yet): a single global root owns the drive. Walkers are spawned
on `root` (GetRoot) or directly on a Folder anchor by id (ListFolder /
NewFolder / NewFile), so the client addresses folders by id.

Sharing (a `SharedWith` edge + native access grants) is intentionally
deferred; the schema below is ready for it.
"""

import from datetime { datetime }

def now() -> str {
    return datetime.now().isoformat();
}

# --- nodes ------------------------------------------------------------------
node Drive {
    has created_at: str = "";
}

node Folder {
    has name: str = "";
    has created_at: str = "";
    has updated_at: str = "";
    has trashed: bool = False;
}

node File {
    has name: str = "";
    has mime: str = "application/octet-stream";
    has size: int = 0;
    has blob_key: str = "";
    has created_at: str = "";
    has updated_at: str = "";
    has trashed: bool = False;
}

# --- edges ------------------------------------------------------------------
edge Contains {}

# --- views (plain data returned to the client) ------------------------------
obj EntryView {
    has id: str = "",
        kind: str = "",      # "folder" | "file"
        name: str = "",
        size: int = 0,
        mime: str = "";
}

obj FolderView {
    has id: str = "",
        name: str = "",
        entries: list[EntryView] = [];
}

# --- walker endpoints -------------------------------------------------------

walker GetRoot {
    can run with Root entry;
}

walker ListFolder {
    can run with Folder entry;
}

walker NewFolder {
    has name: str;
    can run with Folder entry;
}

walker NewFile {
    has name: str,
        mime: str = "text/plain",
        size: int = 0;
    can run with Folder entry;
}

walker UploadFile {
    has name: str,
        mime: str = "application/octet-stream",
        content_b64: str = "";      # the file's bytes, base64-encoded
    can run with Folder entry;
}

walker DownloadFile {
    can run with File entry;         # reports {name, mime, size, content_b64}
}
