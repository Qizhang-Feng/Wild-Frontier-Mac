#!/usr/bin/env python3
"""Package the locally supplied unmodified IPA and native touchHLE as a Mac app."""
from pathlib import Path
import hashlib, plistlib, shutil, subprocess, sys, re, json, html, zipfile, tempfile

root = Path(__file__).resolve().parent
source = root / 'work/touchHLE'
name = 'Wild Frontier'
out = root / 'work'
ipa = root / 'inputs/Wild_Frontier_v1.01.ipa'
sha = '45b0eb6ec4af1cffe93217039ac1832680e52921bd83838c992b59122f123b9d'
if not ipa.is_file() or hashlib.sha256(ipa.read_bytes()).hexdigest() != sha:
    raise SystemExit(f'Expected {ipa} with SHA-256 {sha}')
if sys.argv[1:] == ['--check']:
    print('Verified IPA v1.01')
    raise SystemExit(0)
contents = out / (name + '.app') / 'Contents'
res = contents / 'Resources'
exe = contents / 'MacOS' / 'WildFrontier'
res.mkdir(exist_ok=True, parents=True)
exe.parent.mkdir(exist_ok=True, parents=True)
for folder in ('touchHLE_dylibs','touchHLE_fonts'):
    shutil.copytree(source / folder, res / folder, dirs_exist_ok=True)
shutil.copyfile(source/'touchHLE_default_options.txt', res/'touchHLE_default_options.txt')
if not (res/ipa.name).exists() or hashlib.sha256((res/ipa.name).read_bytes()).hexdigest() != sha:
    shutil.copyfile(ipa, res/ipa.name)
shutil.copyfile(source/'LICENSE', res/'touchHLE-LICENSE.txt')
shutil.copyfile(root/'GPL-3.0.txt', res/'COPYING.txt')
# Render the known local manual once. No remote resources or script execution.
with tempfile.TemporaryDirectory(dir=out) as scratch, zipfile.ZipFile(ipa) as z:
    app = 'Payload/Wawa.app/'
    body = z.read(app+'help.html').decode('utf8')
    rows = []
    for style, paragraph in re.findall(r'<p class="(p[0-9]+)">(.*?)</p>',body,re.S):
        image = re.search(r'<img src="(img/(?:help|game_grade)\.png)">',paragraph)
        if image:
            z.extract(app+image[1],scratch)
            rows.append(['image',image[1]])
        else:
            rows.append([style,html.unescape(re.sub('<[^>]*>','',paragraph)).strip()])
    assert sum(r[0]=='image' for r in rows)==2
    compiler = Path(scratch)/'manual'
    subprocess.run(['clang','-fobjc-arc','-framework','AppKit',root/'manual.m','-o',compiler],check=True)
    subprocess.run([compiler,Path(scratch)/app,res/'Manual.rgba'],input=json.dumps(rows).encode(),check=True)
binpath = source/'target/release/touchHLE'
if exe.exists() and exe.is_symlink():
    raise ValueError('Refusing to replace a symlink')
tmp=exe.with_suffix('.new')
shutil.copy2(binpath, tmp)
tmp.replace(exe)
info = dict(CFBundleIdentifier='local.wildfrontier.touchhle',
    CFBundleName=name, CFBundleDisplayName=name, CFBundleExecutable=exe.name,
    CFBundlePackageType='APPL', CFBundleInfoDictionaryVersion='6.0',
    CFBundleVersion='2', CFBundleShortVersionString='1.0.1',
    LSMinimumSystemVersion='13.0', NSHighResolutionCapable=True,
    NSPrincipalClass='NSApplication', NSHumanReadableCopyright='Local edition powered by touchHLE v0.3.0')
(contents / 'Info.plist').write_bytes(plistlib.dumps(info))
subprocess.run(['codesign','--force','--sign','-','--timestamp=none',contents.parent],check=True)
subprocess.run(['codesign','--verify','--strict','--deep',contents.parent],check=True)
if subprocess.check_output(['lipo', '-archs', exe], text=True).strip() != 'arm64':
    raise SystemExit('Expected an arm64 host binary')
if hashlib.sha256((res/ipa.name).read_bytes()).hexdigest() != sha:
    raise SystemExit('Unexpected bundled IPA')
print(contents.parent)
