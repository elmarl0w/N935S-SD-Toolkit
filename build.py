"""Build the four local recovery ZIPs. Never opens a device or invokes ADB."""
import argparse
import hashlib
from pathlib import Path
import re
import struct
import uuid
import zipfile

from layout import STOCK, TARGET

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
SG_HASH = "c1c4f35e3382fe3dd4f8fd1c166a08d4b9d18e599aad76e14c7bee46fab549b5"
SG_PATH = "david42069/sgdisk"
PREFIX = "META-INF/com/google/android/"
STAGES = ("CHECK-BACKUP", "STOCK-ONLY-ERASE-GPT", "ERASE-AND-FORMAT", "INSTALL-EYLEM")
BASIC_DATA = uuid.UUID("ebd0a0a2-b9e5-4433-87c0-68b6b72699c7")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def entry_table(layout):
    """Samsung uses the first 16 bytes of ANDROID <stock name> as a partition ID."""
    entries = bytearray(128 * 128)
    for i, (name, start, count) in layout.items():
        # Keep the original HIDDEN ID for the new VENDOR partition.
        ident = ("ANDROID " + STOCK[i][0]).encode("ascii")[:16]
        struct.pack_into(
            "<16s16sQQQ72s", entries, (i - 1) * 128, BASIC_DATA.bytes_le,
            ident, start, start + count - 1, 0, name.encode("utf-16le")
        )
    return bytes(entries)


def geometry(table):
    args, checks = [], []
    for i in range(16, 24):
        name, start, count = TARGET[i]
        end = start + count - 1
        pos = (i - 1) * 128
        ident = uuid.UUID(bytes_le=table[pos + 16:pos + 32])
        args.append(
            f'    set -- "$@" --new={i}:{start}:{end} --change-name={i}:{name}'
            f' --typecode={i}:{BASIC_DATA} --partition-guid={i}:{ident}'
        )
        checks.append(
            f"    grep -Eq '^[[:space:]]*{i}[[:space:]]+{start}[[:space:]]+{end}"
            f"""[[:space:]].*[[:space:]]{name}[[:space:]]*$' "$dir/plan" || stop "preview range {i}" """
        )
    return "\n".join(args), "\n".join(checks)


def matches(layout):
    # sysfs reports units of 512 bytes, GPT uses 4096-byte logical blocks.
    return " &&\n".join(
        f"    match {i} {name} {start * 8} {count * 8}"
        for i, (name, start, count) in layout.items()
    )


def source(stem):
    return (SRC / (stem + ".sh")).read_text(encoding="utf-8").strip()


def render(number):
    key = f"{number:02}"
    stock, target = entry_table(STOCK), entry_table(TARGET)
    args, checks = geometry(stock)
    plan = source("plan").replace("@ARGS@", args).replace("@RANGES@", checks)
    plan = plan.replace("@WRITE@", source("write") if number == 2 else "")
    body = source(key).replace("@PLAN@", plan)
    if number in (1, 4):
        body = source("installers") + "\n" + body
    fields = {
        "BODY": body, "STAGE": key, "STOCK": matches(STOCK), "TARGET": matches(TARGET),
        "HASHSTOCK": sha(stock), "HASHTARGET": sha(target), "SGHASH": SG_HASH,
    }
    script = source("base") + "\n"
    for field, value in fields.items():
        script = script.replace(f"@{field}@", value)
    if re.search(r"@[A-Z]+@", script):
        raise ValueError(f"Unresolved template in step {key}")
    return script.encode("utf-8")


def entry(z, name, data, mode=0o755):
    info = zipfile.ZipInfo(name, (2026, 12, 21, 0, 0, 0))
    info.create_system = 3
    info.external_attr = (0o100000 | mode) << 16
    z.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)


def build(archive, output):
    with zipfile.ZipFile(archive) as original:
        info = original.getinfo(SG_PATH)
        if info.file_size != 203088:
            raise ValueError("Unexpected sgdisk size")
        sg = original.read(info)
    if sha(sg) != SG_HASH:
        raise ValueError("Unexpected sgdisk SHA-256")
    output.mkdir(exist_ok=True, parents=True)
    sums = []
    for i, name in enumerate(STAGES, 1):
        script = render(i)
        file = output / f"{i:02}-N935S-v2-{name}.zip"
        with zipfile.ZipFile(file, "w") as z:
            entry(z, PREFIX + "update-binary", script)
            entry(z, PREFIX + "updater-script", b"# Installer in update-binary\n", 0o644)
            entry(z, "tools/sgdisk", sg)
        with zipfile.ZipFile(file) as z:
            if z.testzip() or z.read(PREFIX + "update-binary") != script or z.read("tools/sgdisk") != sg:
                raise ValueError(f"ZIP check failed: {file}")
        sums.append(f"{sha(file.read_bytes())}  {file.name}\n")
        print(file.name)
    (output / "SHA256SUMS.txt").write_bytes("".join(sums).encode("ascii"))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--repartitioner", required=True, type=Path, help="Local Universal Repartitioner 8890 V3.1 ZIP")
    cli.add_argument("--out", type=Path, default=ROOT / "dist")
    opts = cli.parse_args()
    build(opts.repartitioner, opts.out)
