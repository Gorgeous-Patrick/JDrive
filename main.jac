"""JDrive - entry point.

`include server;` registers the walkers/nodes/edges SERVER-side (so the
/walker/* endpoints exist). The client `app` (from ./frontend.cl.jac) is
served at `/` via jac.toml's `base_route_app = "app"`.

Run:  jac start   ->   open http://localhost:8000/
"""

include server;

cl {
    import from .frontend { app as ClientApp }

    def:pub app -> JsxElement {
        return <ClientApp/>;
    }
}
