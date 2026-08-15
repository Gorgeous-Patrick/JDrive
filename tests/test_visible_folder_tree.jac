"""Tests for traversal patterns that are only partly predictable by TTG."""

import from server { Contains, File, Folder, ListFolder, TrashFolder, VisibleFolderTree }

test "VisibleFolderTree skips trashed folders and their descendants" {
    my = Folder(name="My Drive");
    photos = Folder(name="Photos");
    year = Folder(name="2026");
    archive = Folder(name="Archive", trashed=True);
    old_taxes = Folder(name="Old Taxes");
    docs = Folder(name="Docs");

    my +>: Contains :+> photos;
    photos +>: Contains :+> year;
    my +>: Contains :+> archive;
    archive +>: Contains :+> old_taxes;
    my +>: Contains :+> docs;

    my +>: Contains :+> File(name="readme.txt", size=120);
    photos +>: Contains :+> File(name="beach.jpg", size=94000);
    archive +>: Contains :+> File(name="legacy.zip", size=2048);
    old_taxes +>: Contains :+> File(name="2019.pdf", size=4096);

    result = my spawn VisibleFolderTree();

    assert len(result.reports) == 1;
    visible = result.reports[0];
    names = [e.name for e in visible.entries];
    depths = {e.name: e.depth for e in visible.entries};

    assert sorted(names) == sorted(["My Drive", "Photos", "2026", "Docs"]);
    assert "Archive" not in names;
    assert "Old Taxes" not in names;
    assert depths["My Drive"] == 0;
    assert depths["Photos"] == 1;
    assert depths["Docs"] == 1;
    assert depths["2026"] == 2;
}

test "TrashFolder hides a folder from listing and visible tree traversal" {
    my = Folder(name="My Drive");
    visible = Folder(name="Visible");
    hidden = Folder(name="Hidden");
    hidden_child = Folder(name="Hidden Child");

    my +>: Contains :+> visible;
    my +>: Contains :+> hidden;
    hidden +>: Contains :+> hidden_child;

    hidden spawn TrashFolder();
    assert hidden.trashed;

    folder_view = my spawn ListFolder();
    listed = [e.name for e in folder_view.reports[0].entries];
    assert "Visible" in listed;
    assert "Hidden" not in listed;

    tree_result = my spawn VisibleFolderTree();
    tree_names = [e.name for e in tree_result.reports[0].entries];
    assert "Visible" in tree_names;
    assert "Hidden" not in tree_names;
    assert "Hidden Child" not in tree_names;
}
