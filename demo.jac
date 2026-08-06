"""JDrive - a Drive-like file store on Jac's object-spatial graph.

v1: the file/folder hierarchy + core operations. Ownership is implicit via
each anchor's root. Sharing (a SharedWith edge + native access grants) is
intentionally deferred - the schema is ready for it.

Graph:
    Root  +>:Contains:+>  Drive  +>:Contains:+>  Folder("My Drive")
    Folder  +>:Contains:+>  (Folder | File)      # the tree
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
    has blob_key: str = "";      # pointer to the bytes in object storage
    has created_at: str = "";
    has updated_at: str = "";
    has trashed: bool = False;
}

# --- edges ------------------------------------------------------------------
edge Contains {}

# --- walkers ----------------------------------------------------------------

walker init_drive {
    has my_drive: Folder = None;
    can run with Root entry {
        existing = [here ->:Contains:->[?:Drive]];
        if existing {
            drive = existing[0];
        } else {
            drive = Drive(created_at=now());
            here +>: Contains :+> drive;
        }
        folders = [drive ->:Contains:->[?:Folder]];
        if folders {
            self.my_drive = folders[0];
        } else {
            f = Folder(name="My Drive", created_at=now(), updated_at=now());
            drive +>: Contains :+> f;
            self.my_drive = f;
        }
    }
}

walker make_folder {
    has name: str;
    has created: Folder = None;
    can run with Folder entry {
        f = Folder(name=self.name, created_at=now(), updated_at=now());
        here +>: Contains :+> f;
        self.created = f;
    }
}

walker put_file {
    has name: str;
    has mime: str = "application/octet-stream";
    has size: int = 0;
    has blob_key: str = "";
    has created: File = None;
    can run with Folder entry {
        f = File(
            name=self.name, mime=self.mime, size=self.size,
            blob_key=self.blob_key, created_at=now(), updated_at=now()
        );
        here +>: Contains :+> f;
        self.created = f;
    }
}

walker ls {
    has entries: list = [];
    can run with Folder entry {
        for c in [here ->:Contains:->[?:Folder]] {
            self.entries.append("[dir]  " + c.name);
        }
        for c in [here ->:Contains:->[?:File]] {
            self.entries.append("[file] " + c.name + "  (" + str(c.size) + "b)");
        }
    }
}

walker tree {
    has names: list = [];
    can walk with Folder entry {
        self.names.append("[dir]  " + here.name);
        visit [here ->:Contains:->];
    }
    can walk_file with File entry {
        self.names.append("[file] " + here.name);
    }
}

# --- demo -------------------------------------------------------------------
with entry {
    w = root spawn init_drive();
    my = w.my_drive;
    print("My Drive folder:", my.name);

    photos = (my spawn make_folder(name="Photos")).created;
    docs = (my spawn make_folder(name="Docs")).created;

    my spawn put_file(name="readme.txt", mime="text/plain", size=120, blob_key="k1");
    photos spawn put_file(name="beach.jpg", mime="image/jpeg", size=94000, blob_key="k2");
    docs spawn put_file(name="resume.pdf", mime="application/pdf", size=23000, blob_key="k3");

    print("\n== ls My Drive ==");
    for line in (my spawn ls()).entries {
        print("  " + line);
    }

    print("\n== tree ==");
    for line in (my spawn tree()).names {
        print("  " + line);
    }
}
