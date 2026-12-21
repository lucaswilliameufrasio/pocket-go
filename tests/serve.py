"""Exercise the local CLI in a terminal, including NitroUI's interactive quit."""
import os
import pty
import select
import socket
import subprocess
import time
import urllib.request
from pathlib import Path


root = Path(__file__).resolve().parents[1]
with socket.socket() as probe:
    probe.bind(("127.0.0.1", 0))
    port = probe.getsockname()[1]

origin = f"http://127.0.0.1:{port}"
master, slave = pty.openpty()
with subprocess.Popen(
    ["bun", root / "cli/pocket-go.mjs", "start", "--host", "127.0.0.1"],
    stdin=slave, stdout=slave, stderr=slave, start_new_session=True,
    env={**os.environ, "NITRO_DEV_SERVER_URL": origin},
) as server:
    try:
        deadline = time.monotonic() + 15
        output = b""
        while b"pocketgo://open/" not in output or "█".encode() not in output:
            if server.poll() is not None or time.monotonic() >= deadline:
                raise RuntimeError(output.decode(errors="replace")[-500:])
            if select.select([master], [], [], 0.2)[0]:
                output += os.read(master, 8192)
        assert f"pocketgo://open/127.0.0.1/{port}/".encode() in output
        for path in ["/client.js", "/app.js?platform=ios", "/app.js?platform=android"]:
            with urllib.request.urlopen(origin + path, timeout=20) as response:
                assert response.status == 200 and len(response.read()) > 1000
        os.write(master, b"q")
        assert server.wait(timeout=5) == 0
        with socket.socket() as probe:
            assert probe.connect_ex(("127.0.0.1", port)) != 0
        print("OK: link, client, iOS and Android bundles, q and shutdown")
    finally:
        if server.poll() is None:
            os.killpg(server.pid, 15)
        os.close(master)
        os.close(slave)
