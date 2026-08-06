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

impl app.openFolder(id: str, name: str) -> None {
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
}

impl app.refresh -> None {
    if not crumbs {
        return;
    }
    cur = crumbs[-1]["id"];
    result = cur spawn ListFolder();
    folder = result.reports[0] if result.reports else None;
}

impl app.newFolder -> None {
    raw = prompt("New folder name:", "");
    if not raw {
        return;
    }
    name = raw.strip();
    if not name {
        return;
    }
    cur = crumbs[-1]["id"] if crumbs else rootId;
    cur spawn NewFolder(name=name);
    refresh();
}

impl app.newFile -> None {
    raw = prompt("New file name:", "note.txt");
    if not raw {
        return;
    }
    name = raw.strip();
    if not name {
        return;
    }
    cur = crumbs[-1]["id"] if crumbs else rootId;
    cur spawn NewFile(name=name, mime="text/plain", size=0);
    refresh();
}

impl app.uploadPicked(e: ChangeEvent) -> None {
    files = e.target.files;
    if not files or files.length == 0 {
        return;
    }
    file = files.item(0);
    cur = crumbs[-1]["id"] if crumbs else rootId;
    # Base64-encode the raw bytes (handles binary / UTF-8, not just Latin1).
    # Reflect.construct(...) is how jac-client code invokes a JS constructor.
    buf = await file.arrayBuffer();
    bytes = Reflect.construct(Uint8Array, [buf]);
    binary = "";
    n = bytes.length;
    i = 0;
    while i < n {                                   # chunk to dodge apply()'s arg cap
        end = (i + 8192) if (i + 8192) < n else n;
        binary += String.fromCharCode.apply(String, bytes.subarray(i, end));
        i = end;
    }
    cur spawn UploadFile(
        name=file.name,
        mime=(file.type or "application/octet-stream"),
        content_b64=btoa(binary)
    );
    e.target.value = "";
    refresh();
}

impl app.downloadFile(id: str, name: str) -> None {
    result = id spawn DownloadFile();
    if not result.reports {
        return;
    }
    r = result.reports[0];
    a = document.createElement("a");
    a.href = "data:" + r["mime"] + ";base64," + r["content_b64"];
    a.download = r["name"];
    a.click();
}
