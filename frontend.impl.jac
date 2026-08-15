"""JDrive - client handler bodies."""

impl app.handleLogin -> None {
    authError = "";
    if not authUsername.strip() or not authPassword {
        authError = "Please fill in all fields";
        return;
    }
    authLoading = True;
    ok: bool = await jacLogin(authUsername, authPassword);
    authLoading = False;
    if ok {
        localStorage.setItem("jdrive_username", authUsername);
        isLoggedIn = True;
        authPassword = "";
        authError = "";
    } else {
        authError = "Invalid username or password";
    }
}

impl app.handleSignup -> None {
    authError = "";
    if not authUsername.strip() or not authPassword {
        authError = "Please fill in all fields";
        return;
    }
    if len(authPassword) < 4 {
        authError = "Password must be at least 4 characters";
        return;
    }
    authLoading = True;
    result: dict[str, any] = await jacSignup(authUsername, authPassword);
    if result["success"] {
        ok: bool = await jacLogin(authUsername, authPassword);
        authLoading = False;
        if ok {
            localStorage.setItem("jdrive_username", authUsername);
            isLoggedIn = True;
            authPassword = "";
            authError = "";
        } else {
            isSignup = False;
            authError = "Account created - please sign in.";
        }
    } else {
        authLoading = False;
        authError = str(result["error"] if result["error"] else "Signup failed");
    }
}

impl app.handleLogout -> None {
    jacLogout();
    localStorage.removeItem("jdrive_username");
    isLoggedIn = False;
    folder = None;
    tree = None;
    crumbs = [];
    rootId = "";
}

impl app.openDrive -> None {
    result = root spawn GetRoot();
    if result.reports {
        r = result.reports[0];
        rootId = r.id;
        crumbs = [];
        openFolder(r.id, r.name);
    }
}

impl app.openFolder(id: any, name: str) -> None {
    ids = [c["id"] for c in crumbs];
    if id in ids {
        crumbs = crumbs[:ids.index(id) + 1];
    } else {
        crumbs = crumbs + [{"id": id, "name": name}];
    }
    loading = True;
    result = id spawn ListFolder();
    folder = result.reports[0] if result.reports else None;
    loading = False;
    if treeOpen {
        refreshTree(rootId if rootId else id);
    }
}

impl app.refresh -> None {
    if not crumbs {
        return;
    }
    cur = crumbs[-1]["id"];
    result = cur spawn ListFolder();
    folder = result.reports[0] if result.reports else None;
    if treeOpen {
        refreshTree(rootId if rootId else cur);
    }
}

impl app.refreshTree(id: any) -> None {
    if not id {
        tree = None;
        return;
    }
    treeLoading = True;
    result = id spawn VisibleFolderTree();
    tree = result.reports[0] if result.reports else None;
    treeLoading = False;
}

impl app.toggleTree -> None {
    nextOpen = not treeOpen;
    treeOpen = nextOpen;
    if nextOpen {
        cur = rootId if rootId else (crumbs[-1]["id"] if crumbs else "");
        if cur {
            refreshTree(cur);
        }
    }
}

impl app.newFolder -> None {
    raw: any = prompt("New folder name:", "");
    if not raw {
        return;
    }
    name: str = str(raw).strip();
    if not name {
        return;
    }
    cur = crumbs[-1]["id"] if crumbs else rootId;
    cur spawn NewFolder(name=name);
    refresh();
}

impl app.uploadPicked(e: ChangeEvent) -> None {
    files: any = e.target.files;
    if not files or files.length == 0 {
        return;
    }
    file: any = files.item(0);
    cur = crumbs[-1]["id"] if crumbs else rootId;
    # Native multipart upload via XMLHttpRequest (fetch has no upload-progress
    # events). The browser sets the multipart Content-Type/boundary itself.
    # `jac_token` is the client's auth token; Reflect.construct is jac's `new`.
    fd: any = Reflect.construct(FormData, []);
    fd.append("file", file);
    token: str = str(localStorage.getItem("jac_token") or "");
    uploading = True;
    uploadName = str(file.name);
    uploadPct = 0;
    xhr: any = Reflect.construct(XMLHttpRequest, []);
    xhr.upload.onprogress = lambda (ev: any) {
        if ev.lengthComputable and ev.total > 0 {
            uploadPct = Math.round(ev.loaded * 100 / ev.total);
        }
    };
    xhr.onload = lambda (ev: any) {
        uploadPct = 100;
        uploading = False;
        refresh();
    };
    xhr.onerror = lambda (ev: any) {
        uploading = False;
    };
    xhr.open("POST", "/walker/Upload/" + str(cur));
    xhr.setRequestHeader("Authorization", "Bearer " + token);
    xhr.send(fd);
    e.target.value = "";
}

impl app.downloadFile(id: any, name: str) -> None {
    result = id spawn Download();
    if not result.reports {
        return;
    }
    r: any = result.reports[0];
    a: any = document.createElement("a");
    a.href = "data:" + str(r["mime"]) + ";base64," + str(r["content_b64"]);
    a.download = str(r["name"]);
    a.click();
}
