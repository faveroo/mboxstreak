"""Install the exported Hex contents into an isolated consumer project and execute it."""
import io
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

archive = Path(sys.argv[1])
example = Path("examples/consumer")
with tempfile.TemporaryDirectory() as temp:
    base = Path(temp)
    package = base / "package"
    package.mkdir()
    with tarfile.open(archive) as outer:
        payload = outer.extractfile("contents.tar.gz").read()
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:gz") as inner:
        names = set(inner.getnames())
        expected = {"gleam.toml", "src/mboxstreak.gleam", "src/mboxstreak/policy.gleam", "src/mboxstreak_runtime.erl"}
        if not expected.issubset(names) or any(n.startswith(("test/", ".git/", "build/")) for n in names):
            raise SystemExit("Unexpected Hex package layout")
        inner.extractall(package, filter="data")
    consumer = base / "consumer"
    shutil.copytree(example / "src", consumer / "src")
    config = (example / "gleam.toml").read_text(encoding="utf-8")
    (consumer / "gleam.toml").write_text(config.replace('"../.."', '"../package"'), encoding="utf-8")
    run = subprocess.run(["gleam", "run"], cwd=consumer, text=True, stdout=subprocess.PIPE, check=True, timeout=120)
    if run.stdout.splitlines() != ["worker raised", "worker cleared"]:
        raise SystemExit("Unexpected consumer output")
    print("Installed exported package; consumer observed raised and cleared events.")
