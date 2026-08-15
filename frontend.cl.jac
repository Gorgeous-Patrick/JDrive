"""JDrive - client app (served at /). Handler bodies in ./frontend.impl.jac."""

import from "@jac/runtime" { jacSignup, jacLogin, jacLogout, jacIsLoggedIn }
sv import from server {
    GetRoot,
    ListFolder,
    VisibleFolderTree,
    NewFolder,
    Download,
    EntryView,
    FolderView,
    FolderTreeView
}
import "./global.css";

def:pub app -> JsxElement {
    has isLoggedIn: bool = False,
        checkingAuth: bool = True,
        isSignup: bool = False,
        authUsername: str = "",
        authPassword: str = "",
        authError: str = "",
        authLoading: bool = False,
        rootId: any = "",
        folder: FolderView | None = None,
        tree: FolderTreeView | None = None,
        crumbs: list[dict[str, any]] = [],
        loading: bool = False,
        treeOpen: bool = True,
        treeLoading: bool = False,
        uploading: bool = False,
        uploadName: str = "",
        uploadPct: int = 0;

    can with entry {
        isLoggedIn = jacIsLoggedIn();
        checkingAuth = False;
    }
    can with [isLoggedIn] entry {
        if isLoggedIn {
            openDrive();
        }
    }

    async def handleLogin -> None;
    async def handleSignup -> None;
    def handleLogout -> None;
    async def openDrive -> None;
    async def openFolder(id: any, name: str) -> None;
    async def refresh -> None;
    async def refreshTree(id: any) -> None;
    async def toggleTree -> None;
    async def newFolder -> None;
    async def uploadPicked(e: ChangeEvent) -> None;
    async def downloadFile(id: any, name: str) -> None;

    if checkingAuth {
        return <div className="jd-loading">Loading…</div>;
    }

    if not isLoggedIn {
        return
            <div className="jd-auth-screen">
                <form
                    className="jd-auth-card"
                    onSubmit={lambda (e: FormEvent) {
                        e.preventDefault();
                        if isSignup { handleSignup(); } else { handleLogin(); }
                    }}
                >
                    <div className="jd-brand jd-brand-big">▲ JDrive</div>
                    <div className="jd-auth-title">
                        {"Create an account" if isSignup else "Sign in"}
                    </div>
                    <input
                        className="jd-input" type="text" placeholder="Username"
                        value={authUsername} autoFocus
                        onChange={lambda (e: ChangeEvent) { authUsername = e.target.value; }}
                    />
                    <input
                        className="jd-input" type="password" placeholder="Password"
                        value={authPassword}
                        onChange={lambda (e: ChangeEvent) { authPassword = e.target.value; }}
                    />
                    {if authError {
                        <div className="jd-error">{authError}</div>
                    }}
                    <button
                        type="submit" className="jd-btn jd-btn-primary jd-block"
                        disabled={authLoading}
                    >
                        {("…" if authLoading else ("Create account" if isSignup else "Sign in"))}
                    </button>
                    <div className="jd-auth-switch">
                        <a onClick={lambda { isSignup = not isSignup; authError = ""; }}>
                            {(
                                "Have an account? Sign in"
                                    if isSignup
                                    else "New here? Create an account"
                            )}
                        </a>
                    </div>
                </form>
            </div>;
    }

    fv = folder;
    tv = tree;
    curId = crumbs[-1]["id"] if crumbs else rootId;
    myUsername = localStorage.getItem("jdrive_username") or "";
    return
        <div className="jd-app">
            <header className="jd-appbar">
                <div className="jd-brand"><span className="jd-logo">▲</span> JDrive</div>
                <div className="jd-spacer"></div>
                <div className="jd-avatar" title={myUsername}>
                    {(myUsername[:1].upper() if myUsername else "?")}
                </div>
                <button
                    className="jd-btn jd-btn-ghost"
                    onClick={lambda { handleLogout(); }}
                >
                    Sign out
                </button>
            </header>
            <div className="jd-toolbar">
                <nav className="jd-crumbs">
                    {for c in crumbs {
                        <span className="jd-crumb" key={c["id"]}>
                            <a onClick={lambda { openFolder(c["id"], c["name"]); }}>
                                {c["name"]}
                            </a>
                            <span className="jd-sep">›</span>
                        </span>
                    }}
                </nav>
                <div className="jd-spacer"></div>
                <input
                    id="jd-file" type="file" style={{"display": "none"}}
                    onChange={lambda (e: ChangeEvent) { uploadPicked(e); }}
                />
                <button
                    className={("jd-btn jd-btn-active" if treeOpen else "jd-btn")}
                    onClick={lambda { toggleTree(); }}
                >
                    <span className="jd-btn-ic">☰</span> Folders
                </button>
                <button className="jd-btn" onClick={lambda { newFolder(); }}>
                    <span className="jd-btn-ic">＋</span> New folder
                </button>
                <button
                    className="jd-btn jd-btn-primary"
                    onClick={lambda {
                        picker: any = document.getElementById("jd-file");
                        picker.click();
                    }}
                >
                    <span className="jd-btn-ic">↑</span> Upload
                </button>
            </div>
            {if uploading {
                <div className="jd-progress">
                    <div className="jd-progress-info">
                        <span className="jd-progress-name">↑ {uploadName}</span>
                        <span className="jd-progress-pct">{str(uploadPct)}%</span>
                    </div>
                    <div className="jd-progress-track">
                        <div
                            className="jd-progress-fill"
                            style={{"width": str(uploadPct) + "%"}}
                        ></div>
                    </div>
                </div>
            }}
            <div className="jd-body">
                {if treeOpen {
                    <aside className="jd-tree-panel">
                        <div className="jd-tree-head">
                            <span>Folders</span>
                            {if treeLoading { <span className="jd-tree-status">Loading…</span> }}
                        </div>
                        <div className="jd-tree-list">
                            {if tv is not None {
                                for e in tv.entries {
                                    <button
                                        className={(
                                            "jd-tree-row jd-tree-row-active"
                                                if e.id == curId
                                                else "jd-tree-row"
                                        )}
                                        key={e.id}
                                        style={{"paddingLeft": str(10 + e.depth * 16) + "px"}}
                                        onClick={lambda { openFolder(e.id, e.name); }}
                                    >
                                        <span className="jd-tree-icon">▸</span>
                                        <span className="jd-tree-name">{e.name}</span>
                                    </button>
                                }
                            } else {
                                <div className="jd-tree-empty">Loading…</div>
                            }}
                        </div>
                    </aside>
                }}
                <main className="jd-file-pane">
                    {if loading {
                        <div className="jd-empty">Loading…</div>
                    } else {
                        <div className="jd-grid">
                            {if fv is not None {
                                for e in fv.entries {
                                    <div
                                        className={(
                                            "jd-card jd-folder"
                                                if e.kind == "folder"
                                                else "jd-card jd-file"
                                        )}
                                        key={e.id}
                                        onClick={lambda {
                                            if e.kind == "folder" {
                                                openFolder(e.id, e.name);
                                            } else {
                                                downloadFile(e.id, e.name);
                                            }
                                        }}
                                    >
                                        <div className="jd-icon">
                                            {("📁" if e.kind == "folder" else "📄")}
                                        </div>
                                        <div className="jd-cardname">{e.name}</div>
                                        {if e.kind == "file" {
                                            <div className="jd-meta">{str(e.size)} bytes</div>
                                        }}
                                    </div>
                                }
                            }}
                            {if (fv is not None and not fv.entries) {
                                <div className="jd-empty">
                                    This folder is empty — use “+ Folder” or “+ File”.
                                </div>
                            }}
                        </div>
                    }}
                </main>
            </div>
        </div>;
}
