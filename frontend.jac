"""JDrive - client app (served at /). Handler bodies in ./frontend.impl.jac."""

import from "@jac/runtime" { jacSignup, jacLogin, jacLogout, jacIsLoggedIn }
import from .server {
    GetRoot, ListFolder, NewFolder, NewFile, UploadFile, DownloadFile,
    EntryView, FolderView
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
        rootId: str = "",
        folder: FolderView | None = None,
        crumbs: list = [],
        loading: bool = False;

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
    async def openFolder(id: str, name: str) -> None;
    async def refresh -> None;
    async def newFolder -> None;
    async def newFile -> None;
    async def uploadPicked(e: ChangeEvent) -> None;
    async def downloadFile(id: str, name: str) -> None;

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
                <button className="jd-btn" onClick={lambda { newFolder(); }}>
                    <span className="jd-btn-ic">＋</span> New folder
                </button>
                <button
                    className="jd-btn jd-btn-primary"
                    onClick={lambda { document.getElementById("jd-file").click(); }}
                >
                    <span className="jd-btn-ic">↑</span> Upload
                </button>
            </div>
            <div className="jd-body">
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
            </div>
        </div>;
}
