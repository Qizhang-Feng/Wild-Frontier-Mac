"""Read indexed sprite banks and the localized bitmap font from the installed build inputs."""
from pathlib import Path
import collections, json, struct, lzma, zipfile, hashlib

base = Path(__file__).resolve().parents[1]
cache = base/'work/hd'
cache.mkdir(exist_ok=True)
apk = base/'work/audio/WF2-Sound.apk'
assert hashlib.sha256(apk.read_bytes()).hexdigest()==(apk.parent/'sound.sha256').read_text().split()[0]
with zipfile.ZipFile(apk) as z:
    rod=z.read('assets/disk.rod')
ptr,sz=struct.unpack_from('<II',rod,30)
toc=lzma.decompress(rod[20+ptr:20+ptr+sz],format=lzma.FORMAT_ALONE)
def walk(pos=0,parent=''):
    t,n=struct.unpack_from('<II',toc,pos)
    tag=(parent+'/'+toc[pos+8:pos+8+n].decode('cp949')).lstrip('/')
    pos=(pos+8+n+3)&~3
    if t==16:
        count=struct.unpack_from('<I',toc,pos)[0]
        for sub in struct.unpack_from('<%dI'%count,toc,pos+4):
            yield from walk(sub,tag)
    else:
        a,b=struct.unpack_from('<II',toc,pos)
        yield tag,(t,20+a,b)
files=dict(walk())
def read(name):
    t,a,n=files[name]
    b=rod[a:a+n]
    if t==65536 or b.startswith(b'\x5d\0\0\x80\0'):
        b=lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(b,max_length=16<<20)
    return b

glyph_file=base/'work/audio/glyphs.json'
chinese=glyph_file.is_file()
if chinese:
    glyphs=json.loads(glyph_file.read_text())
else:
    glyphs={bytes([lead,trail]).decode('euc_kr'):bytes([lead,trail]).hex()
            for lead in range(176,201) for trail in range(161,255)}
font=read('font.bmf')
assert len(font)==39023
count=0
with (cache/'glyphs.bin').open('wb') as stream:
    for char,code in sorted(glyphs.items()):
        if chinese and not 0x4e00<=ord(char)<=0x9fff:continue
        lead,trail=bytes.fromhex(code)
        off=923+1524*(lead-176)+94
        col=(trail-161)*11
        rows=[sum(1<<x for x in range(11) if font[off+y*130+(col+x)//8] & (128>>((col+x)%8))) for y in range(11)]
        if not any(rows): continue
        stream.write(struct.pack('<12H',ord(char),*rows))
        count+=1

groups=['img_hero','img_enemy','img_npc','img_ui','img_map','spr_map','img_cmn']
stats=collections.Counter()
pixels=0
banks=0
with (cache/'banks.dat').open('wb') as stream:
    for key in sorted(files):
        group=key.split('/')[0]
        if not key.endswith('.lst') or group not in groups:continue
        banks+=1
        name=key[:-4]
        meta=read(key)
        total,block,n=struct.unpack('<III',read(name+'0.bin'))
        data=b''.join(read(name+str(i+1)+'.bin') for i in range(n))
        assert len(data)==total
        pos=4
        for _ in range(struct.unpack_from('<I',meta)[0]):
            length=struct.unpack_from('<I',meta,pos+4)[0]
            pos+=8+length
            assert meta[pos-4:pos]==b'.bmx'
            off,length=struct.unpack_from('<II',meta,pos)
            pos+=8
            image=data[off:off+length]
            w,h,last=struct.unpack_from('<HHB',image)
            depth=next(i for i in (1,2,4,8) if last<1<<i)
            assert len(image)==length==8+3*last+((w*depth+7)//8)*h and 1<=w<=512 and 1<=h<=512
            stream.write(struct.pack('<IBB',length,groups.index(group)+1,depth))
            stream.write(image)
            stats[group]+=1
            pixels+=w*h
        assert pos==len(meta)
assert sum(stats.values())==4790 and banks==106 and count>1000
result=dict(banks=banks,glyphs=count,pixels=pixels,sprites=stats)
print(result)
(cache/'index.json').write_text(json.dumps(result,indent=2))
