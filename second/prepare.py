"""Build the companion APK and music bank from a user-supplied, verified input."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

import controls
import resources

ROOT = Path(__file__).resolve().parent
INPUT = ROOT / "inputs"
WORK = ROOT / "work"
OUTPUT = WORK / "audio"
APKTOOL = INPUT / "apktool.jar"
TOOL_SHA = "dbf930b076c6b9be08d57c449cacefc3bdd6b71ebd59b3066fc0e1f5b14f9423"
KOREAN = "06e345090a7bec3b0036492466022804a46064981f0e4649c1451a7c1cbf20e5"
CHINESE = "11a50a5ad7617372ff19f83484b4bc90729c491b50eeb57bf0c6dd4c95be2d85"


def verified(path, expected):
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise SystemExit(f"Missing or unsupported input: {path}\nExpected SHA-256 {expected}")
    return path


def apktool(*args):
    java = Path(os.environ["JAVA_HOME"]) / "bin/java" if os.getenv("JAVA_HOME") else "java"
    subprocess.run([java, "-Xmx1g", f"-Duser.home={WORK}", "-jar", APKTOOL, *args,
                    "-p", WORK / "framework"], check=True)


def identity():
    private = WORK / "signing"
    private.mkdir(mode=0o700, exist_ok=True)
    key, cert = private / "local.key", private / "local.crt"
    if key.exists() != cert.exists():
        raise SystemExit("Incomplete local identity. Restore the matching key pair before building.")
    if not key.exists():
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                        "-days", "3650", "-subj", "/CN=Local WF2 Build/",
                        "-keyout", key, "-out", cert], check=True)
    return key, cert


def sign(entries, target, scratch):
    # Legacy APK v1 format consumed by the local Android 4.1 image.
    def digest(data):
        return base64.b64encode(hashlib.sha1(data).digest())

    key, cert = identity()
    sections = []
    for name, data in entries.items():
        label = b"Name: " + name.encode() + b"\r\n"
        sections.append((label, label + b"SHA1-Digest: " + digest(data) + b"\r\n\r\n"))
    mf = b"Manifest-Version: 1.0\r\n\r\n" + b"".join(body for _, body in sections)
    sf = b"Signature-Version: 1.0\r\nSHA1-Digest-Manifest: " + digest(mf) + b"\r\n\r\n"
    sf += b"".join(label + b"SHA1-Digest: " + digest(body) + b"\r\n\r\n" for label, body in sections)
    (scratch / "LOCAL.SF").write_bytes(sf)
    subprocess.run(["openssl", "smime", "-sign", "-binary", "-noattr", "-md", "sha1",
                    "-in", scratch / "LOCAL.SF", "-signer", cert, "-inkey", key,
                    "-outform", "DER", "-out", scratch / "LOCAL.RSA"], check=True)
    with zipfile.ZipFile(target, "w") as out:
        for name, data in entries.items():
            out.writestr(name, data, zipfile.ZIP_STORED if name == "assets/disk.rod" else zipfile.ZIP_DEFLATED)
        out.writestr("META-INF/MANIFEST.MF", mf)
        out.writestr("META-INF/LOCAL.SF", sf)
        out.writestr("META-INF/LOCAL.RSA", (scratch / "LOCAL.RSA").read_bytes())
    with zipfile.ZipFile(target) as result:
        assert result.testzip() is None and all(result.read(k) == v for k,v in entries.items())


def main():
    if not __debug__:
        raise SystemExit("Build requires standard Python assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zh", action="store_true", help="Use an existing local Chinese build and glyph map")
    parser.add_argument("--gold", action="store_true", help="Enable the offline in-game gold shop")
    flags = parser.parse_args()
    os.umask(0o077)
    original = verified(INPUT / "WildFrontier2.apk", KOREAN)
    verified(APKTOOL, TOOL_SHA)
    glyphs = None
    if flags.zh:
        original = verified(INPUT / "WF2-ZH-Full.apk", CHINESE)
        glyphs = verified(INPUT / "glyphs.json",
                          "26bbd872c770b7c73f4ed4d7fc01b41ab4b7682259c53ad8fc5956dcbd5edd72").read_bytes()
        assert isinstance(json.loads(glyphs), dict)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        temp = Path(tmp)
        app = temp / "app"
        with zipfile.ZipFile(original) as z:
            data = {n: z.read(n) for n in z.namelist() if not n.startswith("META-INF/")}
        data["assets/disk.rod"], bank = resources.adapt(
            data["assets/disk.rod"], gold=flags.gold, glyphs=json.loads(glyphs) if glyphs else None)
        apktool("d", "-r", "-o", app, original)
        controls.apply(app)
        apktool("b", "-o", temp / "rebuilt.apk", app)
        with zipfile.ZipFile(temp / "rebuilt.apk") as z:
            dex = z.read("classes.dex")
        assert b"WF2Sound" in dex and b"MacKeys;" in dex
        data["classes.dex"] = dex
        sign(data, temp / "WF2-Sound.apk", temp)
        (temp / "game.pcm").write_bytes(bank)
        listing = ""
        for name in ["WF2-Sound.apk", "game.pcm"]:
            target = OUTPUT / name
            (temp / name).replace(target)
            listing += hashlib.sha256(target.read_bytes()).hexdigest() + "  " + str(target.relative_to(ROOT)) + "\n"
        (OUTPUT / "sound.sha256").write_text(listing)
        if glyphs is not None:
            (OUTPUT / "glyphs.json").write_bytes(glyphs)
        else:
            (OUTPUT / "glyphs.json").unlink(missing_ok=True)
        (OUTPUT / "shop-mode").write_text("gold" if flags.gold else "original")
    home = WORK / "home/.android/avd/WF2Mac.avd"
    home.mkdir(parents=True, exist_ok=True)
    if not (home / "config.ini").exists():
        shutil.copyfile(ROOT / "device.ini", home / "config.ini")
    print("Built from", original.name, "with", len(data), "entries")


if __name__ == "__main__":
    main()
