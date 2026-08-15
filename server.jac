"""JDrive backend - nodes, edges, and walker endpoints.

File bytes are stored on the server via the ambient `store()` builtin
(LocalStorage, local disk under ./blobs). Uploads use a native multipart
`UploadFile` field; the File node keeps a `blob_key` = the storage path.

v1: a single global root owns the drive; walkers spawn on `root` (GetRoot) or
on a Folder/File anchor by id. Sharing is deferred; the schema is ready.
"""

import from datetime { datetime }
import from fastapi { UploadFile }

# local-disk object store (no cloud); create_dirs=True by default
glob storage: any = store(base_path="./blobs");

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
    has blob_key: str = "";       # storage path of the bytes
    has created_at: str = "";
    has updated_at: str = "";
    has trashed: bool = False;
}

# --- edges ------------------------------------------------------------------
edge Contains {}

# --- views ------------------------------------------------------------------
obj EntryView {
    has id: str = "",
        kind: str = "",       # "folder" | "file"
        name: str = "",
        size: int = 0,
        mime: str = "";
}

obj FolderView {
    has id: str = "",
        name: str = "",
        entries: list[EntryView] = [];
}

obj FolderTreeEntry {
    has id: str = "",
        name: str = "",
        depth: int = 0,
        path: str = "";
}

obj FolderTreeView {
    has id: str = "",
        entries: list[FolderTreeEntry] = [];
}

# --- walker endpoints -------------------------------------------------------

walker GetRoot {
    can run with Root entry;
}

walker ListFolder {
    can run with Folder entry;
}

walker VisibleFolderTree {
    has start_id: str = "",
        entries: list[FolderTreeEntry] = [],
        depths: dict[str, int] = {},
        paths: dict[str, str] = {},
        reports: list[FolderTreeView] = [];

    can walk with Folder entry;
    can done with Folder exit;
}

walker NewFolder {
    has name: str;
    can run with Folder entry;
}

walker TrashFolder {
    can run with Folder entry;
}

walker Upload {
    has file: UploadFile;         # native multipart file param
    can run with Folder entry;
}

walker Download {
    can run with File entry;      # reports {name, mime, size, content_b64}
}
