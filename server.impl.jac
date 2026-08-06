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
    # Ensure Drive + "My Drive" root folder exist, then report the root folder.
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

impl NewFile.run {
    f = File(
        name=self.name, mime=self.mime, size=self.size,
        created_at=now(), updated_at=now()
    );
    here +>: Contains :+> f;
    report EntryView(id=jid(f), kind="file", name=f.name, size=f.size, mime=f.mime);
}
