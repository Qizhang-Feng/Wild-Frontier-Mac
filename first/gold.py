"""Build the local single-player Lars shelf for the v1.01 touchHLE edition.
Uses only the generated emulator bundle and one hash-pinned, read-only IPA.
Run with macOS system Python and Command Line Tools. No system install.
"""
from pathlib import Path
import copy, hashlib, plistlib, shutil, struct, subprocess, tempfile, zipfile
HERE=Path(__file__).resolve().parent
WORK=HERE/'work'
BASE=WORK/'Wild Frontier.app'
SOURCE=HERE/'inputs'/'Wild_Frontier_v1.01.ipa'
DIST=WORK/'Gold'
APP='Wild Frontier Gold.app'
IPA='Contents/Resources/Wild_Frontier_v1.01.ipa'
GAME='Payload/Wawa.app/Wawa'
DATA='Wild Frontier Data'
SHA='45b0eb6ec4af1cffe93217039ac1832680e52921bd83838c992b59122f123b9d'
EXEC_SHA='d2f39704b6379e61a187914f4a3733f790a7974fe776d9d1ec2f22dca6b6f260'
# Directly usable inventory units. No product IDs, transactions, or network calls.
GOODS=[
 (472,50,'背包扩容'),(477,10,'急救包'),
 (482,50,'属性重置'),(483,50,'技能重置'),(484,80,'属性及技能重置'),
 (507,50,'装备三孔'),(505,20,'取下符文'),(254,50,'特殊驯养工具'),
 (253,100,'无限驯养工具'),(256,100,'无限帐篷'),(485,20,'初级符文包'),
 (486,40,'中级符文包'),(487,60,'高级符文包'),(504,200,'无限帐篷、无限驯养工具及背包组合'),
 (488,30,'配方包 ×3'),(489,60,'配方包 ×7'),
 (490,50,'冒险者套装'),(491,60,'骨片套装'),(492,70,'甲壳套装'),
 (493,80,'鳞片套装'),(494,90,'羽翼套装'),(495,100,'獠牙套装'),
 (496,120,'袭击套装'),(497,150,'水龙套装')]
SHELF=0x2500
QUOTE=0x2200
LOCAL=0x2400
def require(ok, msg):
 if not ok: raise ValueError(msg)
def digest(d): return hashlib.sha256(d).hexdigest()
def arm7(mach):
 magic,count=struct.unpack_from('>II',mach)
 require(magic==0xcafebabe and count==2,'Unexpected architectures')
 return next(off for cpu,sub,off,size,align in struct.iter_unpack('>5I',mach[8:8+count*20]) if (cpu,sub)==(12,9))
def branch(src,dst):
 delta=dst-src-4
 require(not delta%2 and -2**24 <= delta < 2**24,'Branch out of range')
 s=(delta>>24)&1
 j1=1^s^((delta>>23)&1)
 j2=1^s^((delta>>22)&1)
 return struct.pack('<HH',0xf000|(s<<10)|((delta>>12)&1023),0x9000|(j1<<13)|(j2<<11)|((delta>>1)&2047))
def assemble(asm):
 asm="""
.syntax unified
.thumb
.text
.p2align 2
"""+asm
 with tempfile.TemporaryDirectory(dir=WORK/'build') as tmp:
  path=Path(tmp)/'price.o'
  subprocess.run(['clang','-target','armv7-none-eabi','-mthumb','-c','-x','assembler','-','-o',str(path)],input=asm.encode(),check=True)
  raw=path.read_bytes()
  require(raw[:6]==bytes.fromhex("7f454c460101"),'Expected ELF32 object')
  off=struct.unpack_from('<I',raw,32)[0]
  step,num,names=struct.unpack_from('<3H',raw,46)
  sect=[struct.unpack_from('<10I',raw,off+step*i) for i in range(num)]
  strings=raw[sect[names][4]:][:sect[names][5]]
  require(not any(z[1] in (4,9) for z in sect),'Unresolved assembly relocations')
  t=next(z for z in sect if strings[z[0]:].split(bytes(1),1)[0]==b'.text')
  return raw[t[4]:][:t[5]]
def pricing():
 # Quote local stock, retaining the original price path for every other item.
 code=assemble("""
    push {r0,r1,r2,r3}
    ldr r3,[r2]
    cmp r3,#13
    bne regular
    ldr r3,[r2,#4]
    cmp r3,#5
    beq quote
    cbnz r3,regular
    ldr r3,[r2,#24]
    cmp r3,#3
    bne regular
quote:
    cmp r6,#0
    bne regular
    adr r0,prices
loop:
    ldr r1,[r0],#8
    cbz r1,regular
    cmp r1,r12
    bne loop
    ldr r0,[r0,#-4]
    add sp,#16
    pop.w {r4,r5,r6,r8,pc}
regular:
    pop {r0,r1,r2,r3}
    ldr r3,[r2]
    cmp r3,#13
    .byte 0xad,0xfa,0xce,0xbe
.p2align 2
prices:
""")
 marker=bytes.fromhex('adfacebe')
 require(code.count(marker)==1,'Missing branch marker')
 code=code.replace(marker,branch(QUOTE+code.index(marker),0x524b6))
 return code+b''.join(struct.pack('<If',i,c) for i,c,_ in GOODS)+bytes(8)
def local_shelf():
 # Both the in-town vendor and the system-menu shortcut open a new
 # inventory (kind 5). Keep the existing exit destinations and 6x5 grid.
 # Kind 3 still uses the original medicine list. No payment functions run.
 init=assemble("""
    ldr r2,[r4,#4]
    movs r1,#0
    cmp r2,#4
    bne done
    movs r3,#5
    str r3,[r4,#4]
    str r1,[r4,#0x124]
    str r1,[r4,#0x128]
    str r1,[r4,#0x12c]
done:
""")
 init+=branch(LOCAL+len(init),0x5a314)
 grid=assemble(f"""
    cmp r3,#5
    bne medicine
    ldr r12,gold
    movs r0,#{len(GOODS)}
    .byte 0xaa,0xaa,0xee,0xee
medicine:
    ldr r12,normal
    .byte 0xbb,0xbb,0xee,0xee
.p2align 2
gold:   .long {SHELF+8-0x61614}
normal: .long {0xacfc0-0x61614}
""")
 for m,target in [('aaaaeeee',0x6160e),('bbbbeeee',0x6160c)]:
  b=bytes.fromhex(m)
  grid=grid.replace(b,branch(LOCAL+64+grid.index(b),target))
 require(len(init)<=64 and len(grid)<192,'Layout overlap')
 return init.ljust(64,bytes(1))+grid
def patch(src):
 require(digest(src)==EXEC_SHA,'Only the original v1.01 game is supported')
 m=bytearray(src)
 off=arm7(src)-0x1000
 def change(addr,old,new):
  at=off+addr
  require(len(new)==len(old) and src[at:at+len(old)]==old,'Unexpected original data at '+hex(addr))
  m[at:at+len(old)]=new
 require(len(GOODS)<=26 and len(set(i for i,_,_ in GOODS))==len(GOODS),'Invalid goods list')
 for i,c,_ in GOODS:
  require(0<c<=200 and all(m[off+p+4*i]&31==20 for p in [0x8ba00,0x8c214]),'Unexpected item type or price')
 guns=src[off+0xad064:off+0xad06c]
 require(struct.unpack('<4H',guns)==(176,177,178,179),'Invalid shelf')
 shelf=guns+b''.join(struct.pack('<H',i) for i,_,_ in GOODS)
 code=pricing()
 require(QUOTE+len(code)<=LOCAL and SHELF+len(shelf)<=0x26d0,'Check __TEXT padding')
 local=local_shelf()
 change(LOCAL,bytes(len(local)),local)
 change(0x5a310,bytes.fromhex('62680021'),branch(0x5a310,LOCAL))
 change(0x61608,bytes.fromhex('dff838c9'),branch(0x61608,LOCAL+64))
 change(0x5b7be,bytes.fromhex('042b'),bytes.fromhex('052b'))
 change(QUOTE,bytes(len(code)),code)
 change(SHELF,bytes(len(shelf)),shelf)
 change(0x615ac,b'\x04\x21',bytes([len(shelf)//2,0x21]))
 change(0x61f2c,struct.pack('<I',0xad064-0x615b4),struct.pack('<i',SHELF-0x615b4))
 change(0x524b2,bytes.fromhex('13680d2b'),branch(0x524b2,QUOTE))
 return bytes(m)
def build():
 (WORK/'build').mkdir(exist_ok=True)
 require(digest(SOURCE.read_bytes())==SHA,'Invalid IPA')
 with zipfile.ZipFile(SOURCE) as z: result=patch(z.read(GAME))
 (WORK/'build/Wawa.gold').write_bytes(result)
 with tempfile.TemporaryDirectory(dir=WORK/'build') as tmp:
  target=Path(tmp)/APP
  shutil.copytree(BASE,target,symlinks=True)
  with zipfile.ZipFile(SOURCE) as z,zipfile.ZipFile(target/IPA,'w') as out:
   for member in z.infolist():
    out.writestr(copy.copy(member),result if member.filename==GAME else z.read(member),compresslevel=4)
  with zipfile.ZipFile(SOURCE) as a,zipfile.ZipFile(target/IPA) as z:
   require(a.namelist()==z.namelist() and [name for name in a.namelist() if a.read(name)!=z.read(name)]==[GAME],'Unexpected archive changes')
  info=target/'Contents/Info.plist'
  pl=plistlib.loads(info.read_bytes())
  pl.update(CFBundleIdentifier='local.wildfrontier.touchhle.gold',CFBundleName='Wild Frontier Gold',CFBundleDisplayName='Wild Frontier Gold',CFBundleVersion='4')
  info.write_bytes(plistlib.dumps(pl))
  subprocess.run(['codesign','--force','--sign','-',str(target)],check=True)
  subprocess.run(['codesign','--verify','--deep','--strict',str(target)],check=True)
  DIST.mkdir(exist_ok=True)
  final=DIST/APP
  if final.exists():
   keep=Path(tempfile.mkdtemp(prefix='previous-',dir=WORK/'build'))
   final.rename(keep/APP)
  target.rename(final)
  print('Created',final)
 require(digest(SOURCE.read_bytes())==SHA,'IPA changed')
if __name__=='__main__':build()
