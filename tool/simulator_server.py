"""Opens the PathLume simulator in the browser. Close the window to stop it."""
import functools
import http.server
import pathlib
import sys
import webbrowser

folder = pathlib.Path(sys.argv[1]).resolve()


class Handler(http.server.SimpleHTTPRequestHandler):
    # Windows may have these types registered wrongly, which stops the app from loading.
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".js": "text/javascript",
        ".mjs": "text/javascript",
        ".wasm": "application/wasm",
        ".json": "application/json",
    }

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, *args):
        pass


port = int(sys.argv[2]) if len(sys.argv) > 2 else 8088
server = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Handler, directory=folder))
print(f"PathLume simulator: http://localhost:{port}  (close this window to stop)")
if "--no-browser" not in sys.argv:
    webbrowser.open(f"http://localhost:{port}")
server.serve_forever()
