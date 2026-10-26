"""Regression coverage for the DBridge-like OOP/SQL baseline."""

import os;
import from pathlib { Path }
import from typing { cast }
import from jaclang { JacRuntimeInterface as Jac }
import from server {
    Contains,
    File,
    Folder,
    VisibleFolderTree,
    dbridge_like_visible_folder_tree
}

def _jid(value: any) -> str {
    return jid(value);
}

def _folder_rows(entries: list) -> list {
    return [
        {"id": e.id, "name": e.name, "depth": e.depth, "path": e.path}
        for e in entries
    ];
}

def _commit_graph() -> None {
    cast(any, Jac.get_context().mem).commit();
}

test "dbridge_like VisibleFolderTree preserves visible tree semantics" {
    tmp = Path("/tmp") / f"jdrive-dbridge-like-{os.getpid()}";
    tmp.mkdir(parents=True, exist_ok=True);
    os.environ["JAC_DBRIDGE_LIKE_ACTUAL_FILE"] = str(tmp / "actual.uuids");
    os.environ["JAC_DBRIDGE_LIKE_PREFETCH_FILE"] = str(tmp / "prefetch.uuids");
    os.environ["JAC_DBRIDGE_LIKE_PROFILE_DIR"] = str(tmp / "profile");
    os.environ["JAC_DBRIDGE_LIKE_PROFILE_CSV"] = str(tmp / "profile" / "profile.csv");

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
    Jac.save(my);
    _commit_graph();

    actual = dbridge_like_visible_folder_tree(_jid(my));
    expected = my spawn VisibleFolderTree();

    reports = cast(list, actual["reports"]);
    visible = reports[0];
    expected_visible = expected.reports[0];
    names = [e.name for e in visible.entries];
    depths = {e.name: e.depth for e in visible.entries};
    metrics = cast(dict, actual["metrics"]);

    actual_rows = _folder_rows(visible.entries);
    expected_rows = _folder_rows(expected_visible.entries);
    assert actual_rows == expected_rows;
    assert sorted(names) == sorted(["My Drive", "Photos", "2026", "Docs"]);
    assert "Archive" not in names;
    assert "Old Taxes" not in names;
    assert depths["My Drive"] == 0;
    assert depths["Photos"] == 1;
    assert depths["Docs"] == 1;
    assert depths["2026"] == 2;
    assert int(metrics["visited"]) == 4;
    assert int(metrics["query_count"]) == 4;
    assert int(metrics["overfetch_ids"]) == 0;
    assert int(metrics["undercoverage_ids"]) == 1;
}
