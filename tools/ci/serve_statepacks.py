#!/usr/bin/env python3
"""Serves a directory over https on 127.0.0.1 for the state-pack download UI test.

  serve_statepacks.py --dir build/ws18/statepack --port 8766 --cert cert.pem --key key.pem

The app only downloads over https, so the job makes a throwaway certificate and installs it as a root in the simulator
with `simctl keychain add-root-cert`. It is a plain static server: manifest.json and the pack.
"""
import argparse
import functools
import ssl
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dir", required=True)
    parser.add_argument("--port", type=int, default=8766)
    parser.add_argument("--cert", required=True)
    parser.add_argument("--key", required=True)
    args = parser.parse_args()
    handler = functools.partial(SimpleHTTPRequestHandler, directory=args.dir)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.cert, args.key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    print(f"https on 127.0.0.1:{args.port} serving {args.dir}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
