"""JDrive backend - walker bodies."""

def _folder_view(f: Folder) -> FolderView {
    entries: list[EntryView] = [];
    for c in [f ->:Contains:->[?:Folder]] {
        if not c.trashed {
            entries.append(EntryView(id=jid(c), kind="folder", name=c.name));
        }
    }
    for c in [f ->:Contains:->[?:File]] {
        if not c.trashed {
            entries.append(
                EntryView(
                    id=jid(c), kind="file", name=c.name, size=c.size, mime=c.mime
                )
            );
        }
    }
    return FolderView(id=jid(f), name=f.name, entries=entries);
}

impl GetRoot.run {
    existing = [here ->:Contains:->[?:Drive]];
    if existing {
        drive = existing[0];
    } else {
        drive = Drive(created_at=now());
        here +>: Contains :+> drive;
    }
    folders = [drive ->:Contains:->[?:Folder]];
    if folders {
        my = folders[0];
    } else {
        my = Folder(name="My Drive", created_at=now(), updated_at=now());
        drive +>: Contains :+> my;
    }
    report EntryView(id=jid(my), kind="folder", name=my.name);
}

impl ListFolder.run {
    report _folder_view(here);
}

impl NewFolder.run {
    f = Folder(name=self.name, created_at=now(), updated_at=now());
    here +>: Contains :+> f;
    report EntryView(id=jid(f), kind="folder", name=f.name);
}

impl Upload.run {
    fname = self.file.filename or "file";
    fmime = self.file.content_type or "application/octet-stream";
    f = File(
        name=fname, mime=fmime, size=0, created_at=now(), updated_at=now()
    );
    here +>: Contains :+> f;
    key = jid(f);                       # storage path = the file's own id
    storage.upload(self.file.file, key);
    meta = storage.get_metadata(key);
    f.blob_key = key;
    f.size = meta.get("size", 0) if meta else 0;
    report EntryView(id=jid(f), kind="file", name=f.name, size=f.size, mime=f.mime);
}

impl Download.run {
    import from base64 { b64encode }
    content = "";
    if here.blob_key and storage.exists(here.blob_key) {
        data = storage.download(here.blob_key);       # bytes (destination=None)
        if data is not None {
            content = b64encode(data).decode("ascii");
        }
    }
    report {
        "name": here.name, "mime": here.mime,
        "size": here.size, "content_b64": content
    };
}
