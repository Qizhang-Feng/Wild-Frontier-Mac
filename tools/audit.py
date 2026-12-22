"""Inspect the Git index, including ignored paths that were force-added."""
from pathlib import PurePosixPath
import re
import subprocess
import sys

SAFE_NAMES = {".gitignore", ".gitattributes", "LICENSE", "GPL-3.0.txt"}
SAFE_EXT = {".md",".py",".sh",".command",".patch",".m",".mm",".swift",".c",
            ".cpp",".h",".hpp",".metal",".ini",".sb",".yml"}
EXCLUDE = {"original","inputs","work","private","dist","logs","build","target","backups","sdk"}
SECRET = re.compile(
    rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----|github_pat_[a-zA-Z0-9_]{20,}|"
    rb"gh[pousr]_[a-zA-Z0-9]{25,}|/Us[e]rs/[^/\s]+/|/priv[a]te/var/folders/|"
    rb"(?im:^grpc\.token\s*=\s*\S+)|https?://[^\s/]+:[^\s/]+@"
)


def problem(name, mode, content):
    p = PurePosixPath(name)
    if mode not in ("100644", "100755"):
        return "symlink, submodule or unsupported file mode"
    if EXCLUDE.intersection(p.parts) or any(s.endswith((".app",".avd")) for s in p.parts):
        return "local directory"
    if p.name not in SAFE_NAMES and p.suffix not in SAFE_EXT:
        return "file type outside source list"
    if len(content)>160*1024 or b"\0" in content:
        return "large or binary file"
    try:
        content.decode("utf8")
    except UnicodeDecodeError:
        return "non-UTF8 content"
    if SECRET.search(content) or b"GIT binary " + b"patch" in content:
        return "possible local path, secret or binary payload"
    return None


def main():
    entries = subprocess.check_output(["git","ls-files","-s","-z"]).split(b"\0")
    count = 0
    denied = []
    for entry in filter(None, entries):
        meta, raw = entry.split(b"\t",1)
        mode, oid, stage = meta.decode().split()
        name = raw.decode()
        content = subprocess.check_output(["git","cat-file","blob",oid]) if mode.startswith("100") else b""
        issue = problem(name,mode,content)
        if issue or stage!="0":
            denied.append((name,issue or "unmerged"))
        count += 1
    if denied or not count:
        for name, issue in denied:
            print(issue, name, file=sys.stderr)
        raise SystemExit("No clean source snapshot selected")
    print(f"Source check passed for {count} tracked files")


if __name__=="__main__":
    main()
