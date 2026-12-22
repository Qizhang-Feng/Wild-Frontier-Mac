"""Public smoke tests. No game, network, real audio device or credentials."""
from pathlib import Path
import ast
import hashlib
import os
import platform
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT/"second"),str(ROOT/"tools")]
from audit import problem
import prepare
import resources


class SourceTests(unittest.TestCase):
    def test_guard(self):
        for name in ["first/inputs/game.ipa","second/work/key.py","logs/device.md",
                     "output.apk","app.app/code.m","key.pem","slot.sav","sd.img"]:
            self.assertIsNotNone(problem(name,"100644",b"sample"))
        self.assertIsNotNone(problem("x.py","120000",b"x"))
        self.assertIsNotNone(problem("x.py","100644",b"a\x00b"))
        self.assertIsNotNone(problem("x.py","100644",b"-----BEGIN "+b"PRIVATE KEY-----"))
        self.assertIsNone(problem("first/package.py","100644",b"pass"))

    def test_inputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/"dummy"
            p.write_bytes(b"dummy")
            self.assertEqual(p,prepare.verified(p,hashlib.sha256(b"dummy").hexdigest()))
            with self.assertRaises(SystemExit):
                prepare.verified(p,prepare.KOREAN)

    def test_resource_roundtrip(self):
        data=bytes(range(256))*10
        import lzma
        self.assertEqual(lzma.decompress(resources.pack(data),format=lzma.FORMAT_ALONE),data)

    def test_sources(self):
        tracked=subprocess.check_output(["git","ls-files","-z"],cwd=ROOT).decode().split("\0")
        for name in filter(None,tracked):
            path=ROOT/name
            if path.suffix==".py":
                ast.parse(path.read_text(),filename=name)
            elif path.suffix in (".command",".sh"):
                subprocess.run(["bash","-n",path],check=True)
        changes=subprocess.check_output(["git","apply","--numstat","first/WildFrontier-touchHLE.patch"],cwd=ROOT)
        self.assertIn(b"src/window.rs",changes)

    @unittest.skipUnless(platform.system()=="Darwin","AudioToolbox requires macOS")
    def test_audio_with_synthetic_samples(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe=Path(tmp)/"sound"
            bank=Path(tmp)/"test.pcm"
            # A short synthetic square wave in the same PCM format.
            bank.write_bytes(b"WF2PCM01"+(struct.pack("<I",1600)+bytes([88,88,168,168])*800)*96)
            subprocess.run(["clang","-O2","-Wall","-Wextra","-Werror",ROOT/"second/audio/player.c",
                            "-framework","AudioToolbox","-o",exe],check=True)
            subprocess.run([exe,bank,"--test"],check=True)
            bank.write_bytes(b"truncated")
            self.assertNotEqual(0,subprocess.run([exe,bank,"--test"],capture_output=True).returncode)


if __name__=="__main__":
    unittest.main()
