"""Use the TinyCC from a successful --forth boot to compile and run twice(21).

Run from the repository root on your own build. qemu-i386 runs the
guest programs with your host permissions.
"""
from hashlib import sha256
from pathlib import Path
import subprocess
import tempfile

BOOT = Path("build-out/boot/tinycc")
SOURCE = """int twice(int n) { return n + n; }
int main(void) { return twice(21); }
"""

# Only these six files will be written to the temporary directory.
FILES = {
    "/usr/bin/tcc": "tcc",
    "/usr/lib/mes/crt1.o": "crt1.o",
    "/usr/lib/mes/crti.o": "crti.o",
    "/usr/lib/mes/crtn.o": "crtn.o",
    "/usr/lib/mes/libc.a": "libc.a",
    "/usr/lib/mes/tcc/libtcc1.a": "libtcc1.a",
}


def extract(folder):
    # The first ten records follow the order of live-bootstrap's manifest.
    # The first two compilers differ. All six files we use must match.
    wanted = FILES.copy()
    with (BOOT / "disk.img").open("rb") as disk:
        for line in (BOOT / "published.sha256").read_text().splitlines():
            digest, path = line.split()
            kind, size, name = disk.readline(512).decode("ascii").split()
            if kind != "src" or name != path or not size.isdecimal():
                raise ValueError(f"expected an export for {path}")
            if path not in wanted:
                disk.seek(int(size), 1)
                continue
            data = disk.read(int(size))
            if len(data) != int(size) or sha256(data).hexdigest() != digest:
                raise ValueError(f"{path} differs from the published file")
            (folder / wanted.pop(path)).write_bytes(data)
    if wanted:
        raise ValueError(f"missing exports: {list(wanted)}")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        extract(folder)
        print(SOURCE, end="", flush=True)
        (folder / "answer.c").write_text(SOURCE)
        (folder / "tcc").chmod(0o700)
        subprocess.run(["qemu-i386", "./tcc", "-nostdlib", "-static", "-o", "answer",
                        "crt1.o", "crti.o", "answer.c", "libc.a", "libtcc1.a", "crtn.o"],
                       cwd=folder, check=True)
        result = subprocess.run(["qemu-i386", "./answer"], cwd=folder, capture_output=True)
        if result.returncode != 42 or result.stdout or result.stderr:
            raise RuntimeError(result)
        print("guest TinyCC: twice(21) exited 42")


if __name__ == "__main__":
    main()
