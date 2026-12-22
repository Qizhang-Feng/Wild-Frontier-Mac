#pragma once
#include <cstdint>
#include <algorithm>
namespace tiles {
using u16=uint16_t;
using u32=uint32_t;
using u64=uint64_t;

// Input is RGBA in memory. The Android renderer uses unexpanded RGB565.
inline u16 rgb(u32 x) {
    return ((x & 248)<<8) | ((x >> 5)&0x7e0) | ((x >> 19)&31);
}
inline u64 mix(u64 v){
    v ^= v>>30;
    v *= 0xbf58476d1ce4e5b9ULL;
    v ^= v>>27;
    v *= 0x94d049bb133111ebULL;
    return v^(v>>31);
}
inline u64 signature(const u16 *p,int pitch){
    auto row=[](const u16 *a){return u64(a[-1])|(u64(a[0])<<16)|(u64(a[1])<<32);};
    return (mix((row(p-pitch)*0x9E3779B185EBCA87ULL) ^ (row(p)*0xD6E8FEB86659FD93ULL) ^ row(p+pitch)) | 1) & ~u64(2);
}
// Alternate signature for palette swaps, day/night and weather tints.
// Compare 64 local relations across the 5x5 footprint without scoring colours.
inline u64 shape(const u16 *p,int pitch){
    u64 bits=0;
    for(int y=-2;y<=2;y++){
        const auto a=p+y*pitch;
        for(int x=-2;x<2;x++)bits=bits*2+(a[x]==a[x+1]);
        if(y<2){
            for(int x=-2;x<=2;x++)bits=bits*2+(a[x]==a[x+pitch]);
            for(int x=-2;x<2;x++)bits=bits*2+(a[x]==a[x+pitch+1]);
            for(int x=0;x<=1;x++)bits=bits*2+(a[x]==a[x+pitch-1]);
        }
    }
    if(__builtin_popcountll(bits)<7)return 0;
    return mix(bits)|3;
}
// Each byte describes the coverage of a corner on an 8x8 subpixel grid.
// Values select colours from the original sprite, including palette swaps.
struct Tile {u64 key; u32 code; u32 groups;};
constexpr unsigned slots=1<<22;
constexpr unsigned limit=8;
struct Directory {
    Tile *table=nullptr;
    Directory():table(new Tile[slots]()) {}
    ~Directory(){delete[] table;}
    Tile* find(u64 key) const {
        for(unsigned i=0;i<limit;i++){
            Tile &e=table[((key>>2)+i)&(slots-1)];
            if(e.key==key || !e.key)return &e;
        }
        return nullptr;
    }
};
}
