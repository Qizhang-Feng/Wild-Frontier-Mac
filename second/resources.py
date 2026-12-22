"""Transform a verified local game resource archive. No game data is stored here."""
import struct, lzma, wave, io

def read_index(data):
    pos,n=struct.unpack_from('<II',data,30)
    return lzma.decompress(data[pos+20:pos+20+n],format=lzma.FORMAT_ALONE)
def pack(data):
    raw=lzma.compress(bytes(data),format=lzma.FORMAT_ALONE,filters=[dict(id=lzma.FILTER_LZMA1,dict_size=1<<24,preset=6)])
    return raw[:5]+struct.pack('<Q',len(data))+raw[13:]
def walk(buf,p=0,parent=''):
    kind,n=struct.unpack_from('<II',buf,p)
    name=buf[p+8:p+8+n].decode('cp949')
    name=(parent+'/'+name).lstrip('/')
    off=(p+8+n+3)&~3
    if kind==16:
        for child in struct.unpack_from('<%dI'%struct.unpack_from('<I',buf,off)[0],buf,off+4):
            yield from walk(buf,child,name)
    else:
        a,l=struct.unpack_from('<II',buf,off)
        yield name,(off,a+20,l)

def adapt(rod, gold=False, glyphs=None):
    toc=bytearray(read_index(rod))
    files=dict(walk(toc))
    target='WildFrontier2.exe'
    _,a,l=files[target]
    exe=bytearray(lzma.decompress(rod[a:a+l],format=lzma.FORMAT_ALONE))
    initial=bytes(exe)
    def word(off,old,new):
        assert struct.unpack_from('<I',exe,off)[0]==old
        struct.pack_into('<I',exe,off,new)
    if gold:
        # The menu page retains its own inventory and back navigation. Reuse the
        # game's existing ordinary shop for BOTH selection and drawing, mode 0.
        word(0x544b0,0xe3a01001,0xe3a01000)
        word(0x57a64,0x03a03001,0x03a03000)
        # Gold shop supports adjustable quantities. Drop duplicate bundle sizes.
        items=[0xd00,0xd01,0xd02,0xd0a,0xd03,0xa1d,
               0xd04,0xd05,0xd06,0xc07,0xa1b,0xa1c,
               0xd07,0xd08,0xd09,0xd1d,0xd1e,0xd1f,
               *range(0xd13,0xd1d)]
        assert len(items)==len(set(items))==28
        assert struct.unpack_from('<I',exe,0x5206c)[0]==0xe3a09c0d
        # Emit the same halfword stores as the stock catalogue in its old space.
        # Original stack layout: 36 item codes then a separate array of counts.
        words=[]
        for i,code in enumerate(items):
            offset=2*i
            words.extend([0xe3a03c00 | (code>>8),0xe3833000|(code&255),
                          0xe1cd30b0|((offset&0xf0)<<4)|(offset&15)])
        # Continue at the page-specific display state initializer. The former writes
        # of quantity slots are now redundant; replace them with one fixed quantity.
        state=0x5206c+len(words)*4
        assert state<=0x52268-16
        def loadpc(where,old):
            ins=struct.unpack_from('<I',exe,old)[0]
            assert (ins&0xffff0000)==0xe59f0000
            return (ins&0xfffff000)|(old+(ins&4095)-where)
        words.extend([loadpc(state,0x521b8),0xe3a01002,loadpc(state+8,0x521c0),0xe5c31000])
        words.append(0xea000000|((0x52268-(state+16)-8)//4))
        assert 0x5206c+len(words)*4<=0x52268
        struct.pack_into('<%dI'%len(words),exe,0x5206c,*words)
        word(0x52298,0xe3a0e024,0xe3a0e000|len(items))
        word(0x522a0,0xe3a00e12,0xe3a00000|len(items)*8)
        word(0x522f8,0xe4952004,0xe3a02001)
        word(0x5230c,0xe3540e12,0xe3540000|len(items)*8)
        if glyphs is not None:
            label = 0xe301e
            assert exe[label:label+4] == b'Gold'
            exe[label:label+4] = bytes.fromhex(glyphs['金'] + glyphs['币'])
    # Keep the game's own decision about when to play and which track is enabled.
    # The legacy build fetches a handle but never sends samples. Carry a tagged
    # notification through the integer event driver. Only the new Android adapter
    # consumes those tags; ordinary feedback events keep their original path.
    def arm_branch(pc, to, link=False):
        assert (to-pc)%4==0 and abs(to-pc)<0x2000000
        return (0xeb000000 if link else 0xea000000)|(((to-pc-8)//4)&0xffffff)
    assert exe[0x3dcdc:0x3dd00].hex()=='04e02de500e0a0e160209fe52c3692e5000053e31300000a000051e3181082e514e08215'
    assert exe[0x17044:0x17054].hex()=='04e02de5289a00eb04e09de41eff2fe1'
    # Keep the current ID and loop flag, and send both play and explicit stop
    # through a shared tail with one saved return address on the ARM stack.
    struct.pack_into('<7I',exe,0x3dd00,
     0xe582e010,             # str lr,[r2,#16]
     0xe1a0000e,             # mov r0,lr
     0xe2801c05,             # add r1,r0,#0x500
     0xe3a00050,             # mov r0,#80
     arm_branch(0x3dd10,0xcc72c,True),
     0xe49de004,0xe12fff1e)
    struct.pack_into('<2I',exe,0x1704c,0xe3a0007f,arm_branch(0x17050,0x3dd08))
    # The phone had one shared playback voice. Let effects overlap music on Mac.
    word(0x19394,0x1a000006,0xea000006) # no priority eviction between streams
    word(0x193c8,arm_branch(0x193c8,0x3d8f0,True),0xe1a00000) # explicit stops still clear the loop
    word(0x3dcf8,0xe5821018,0x15821018) # FX leave the map loop intact
    word(0x3dd00,0xe582e010,0x1582e010)
    assert len(initial)==len(exe)
    out=bytearray(rod[:38])
    for name,(field,s,n) in sorted(files.items(),key=lambda it:it[1][1]):
        segment=rod[s:s+n]
        if name==target:segment=pack(exe)
        struct.pack_into('<II',toc,field,len(out)-20,len(segment))
        out.extend(segment)
    compressed=pack(toc)
    struct.pack_into('<II',out,30,len(out)-20,len(compressed))
    out.extend(compressed)
    out.extend(struct.pack('<I',len(out)-20))
    out.extend(rod[-20:])
    actual=dict(walk(read_index(out)))
    assert set(actual)==set(files)
    for name,(_,s,n) in actual.items():
        _,old,size=files[name]
        if name==target:assert lzma.decompress(out[s:s+n],format=lzma.FORMAT_ALONE)==exe
        else:assert out[s:s+n]==rod[old:old+size]
    # Use samples from this copy of the game. No network requests, conversions
    # or audio files to load while exploring a map.

    samples=bytearray(b'WF2PCM01')
    for i in range(96):
        _,pos,length=files['snd/%02d.wav'%i]
        data=rod[pos:pos+length]
        if not data.startswith(b'RIFF'):
            data=lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(data,max_length=1<<22)
        with wave.open(io.BytesIO(data)) as w:
            assert (w.getnchannels(),w.getframerate(),w.getsampwidth())==(2,8000,1)
            pcm=w.readframes(w.getnframes())
            assert len(pcm)==w.getnframes()*2 and len(pcm)>2 and min(pcm)<128<max(pcm)
            samples.extend(struct.pack('<I',w.getnframes()))
            samples.extend(pcm)
    return bytes(out), bytes(samples)
