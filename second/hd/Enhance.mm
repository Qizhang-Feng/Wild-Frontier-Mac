#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#include "Tiles.hpp"
#include "Enhance.h"
#include <array>
#include <vector>
#include <map>
#include <cstring>
#include <cstdio>

using namespace tiles;
namespace {
constexpr int W=400,H=240,N=W*H;
constexpr int grid=32;
using Rows=std::array<u16,11>;
struct Letter {Rows mask; int slot, first, y;};
struct Stamp {int pos,slot; u32 color;};
std::vector<Letter> glyphs;
std::array<std::vector<unsigned short>,65536> lookup;
Directory atlas;
std::array<u16,N> colors;
std::array<unsigned char,N> stamped;
std::vector<Stamp> found;
std::array<u32,N> lastScene;
std::array<uint8_t,N> patternGroups;
std::array<uint8_t,N> dirty;
std::array<uint8_t,N> horizontally;
// Compare against the previous native frame. The filtered footprint is 5x5,
// so a moving edge invalidates a two-pixel halo on every side.
void invalidate(const u32 *src){
    for(int i=0;i<N;i++)dirty[i]=src[i]!=lastScene[i];
    for(int i=2;i<N-2;i++)
        horizontally[i]=dirty[i-2]|dirty[i-1]|dirty[i]|dirty[i+1]|dirty[i+2];
    for(int i=2*W+2;i<N-2*W-2;i++)
        dirty[i]=horizontally[i-2*W]|horizontally[i-W]|horizontally[i]|horizontally[i+W]|horizontally[i+2*W];
}
std::array<Pixel,N> lastOutput;
Counts cached={};
int lastMode=-1;
inline unsigned bucket(unsigned k){return (k*2654435761u)>>16;}

// A 32-pixel grid preserves the square, stepped silhouette of the source
// while exposing the interior strokes that disappear in a 9-pixel bitmap.
static bool drawLetter(CGContextRef ctx, CTFontRef font, UniChar ch, int slot){
    CGGlyph glyph;
    if(!CTFontGetGlyphsForCharacters(font,&ch,&glyph,1) || !glyph)return false;
    CGRect bounds=CTFontGetBoundingRectsForGlyphs(font,kCTFontOrientationHorizontal,&glyph,nullptr,1);
    const CGFloat step=std::min(1.0,28.0/std::max(bounds.size.width,bounds.size.height));
    CGContextSaveGState(ctx);
    const int x=slot%64*grid, y=slot/64*grid;
    CGContextTranslateCTM(ctx,x+16,2048-y-16);
    CGContextScaleCTM(ctx,step,step);
    CGPoint origin={-CGRectGetMidX(bounds),-CGRectGetMidY(bounds)};
    CTFontDrawGlyphs(font,&glyph,&origin,1,ctx);
    CGContextRestoreGState(ctx);
    return true;
}
inline unsigned mask11(const u32* p,u32 c){
    unsigned result=0;
    for(int j=0;j<11;j++)result|=unsigned(p[j]==c)<<j;
    return result;
}
inline unsigned mask20(const u32* p,u32 c){
    unsigned result=0;
    for(int j=0;j<20;j++)result|=unsigned(p[j]==c)<<j;
    return result;
}
static void match(const u32* src){
    found.clear();
    stamped.fill(0);
    // Semi-bold and regular templates are keyed by the first two nonempty
    // rows. Every row, including margins, is verified before replacing ink.
    for(int y=1;y<H-8;y++)for(int x=1;x<W-1;x++){
        int pos=y*W+x;
        const u32 *s=src+pos;
        u32 c=*s;
        if(stamped[pos] || c==s[-1] || c==s[-W])continue;
        unsigned top=mask20(s-9,c), next=mask20(s-9+W,c);
        if(!next)continue;
        for(int left=1;left<=9;left++){
            unsigned a=(top>>(9-left))&2047;
            if((a&((1u<<left)-1))!=0 || x<left)break;
            if(x-left>W-11)continue;
            unsigned b=(next>>(9-left))&2047;
            if(!b)continue;
            auto &list=lookup[bucket(a|(b<<11))];
            bool hit=false;
            for(int idx:list){
                const auto &l=glyphs[idx];
                if(l.first!=left || l.mask[l.y]!=a || l.mask[l.y+1]!=b)continue;
                int v=y-l.y, u=x-left, start=W*v+u;
                if(v<0 || v>H-11)continue;
                bool good=true;
                for(int r=0;r<11;r++){
                    if(r==l.y || r==l.y+1)continue;
                    if(mask11(src+start+r*W,c)!=l.mask[r]){good=false;break;}
                }
                if(!good || stamped[start+5*W+5]) continue;
                found.push_back({start,l.slot,c});
                for(int r=0;r<11;r++)memset(&stamped[start+r*W],1,11);
                hit=true; break;
            }
            if(hit)break;
        }
    }
}
static void fill(const u32 *src,Pixel* out){
    // Reconstruct only the old ink. A nearest sample from each side avoids
    // introducing colours outside the game's palette in the background.
    for(auto mark:found){
        int pos=mark.pos;
        for(int j=0;j<11;j++)for(int i=0;i<11;i++){
            int k=pos+j*W+i;
            Pixel &dst=out[k];
            dst.type=(mark.slot+1)<<8|j<<4|i;
            dst.ink=mark.color;
            if(src[k]!=mark.color)continue;
            for(int d=1;d<=10;d++){
                if(i>=d && src[k-d]!=mark.color){dst.rgba=src[k-d];break;}
                if(i+d<=10 && src[k+d]!=mark.color){dst.rgba=src[k+d];break;}
                if(j>=d && src[k-d*W]!=mark.color){dst.rgba=src[k-d*W];break;}
                if(j+d<=10 && src[k+d*W]!=mark.color){dst.rgba=src[k+d*W];break;}
            }
        }
    }
}
}


int hdPrepare(uint8_t *bitmap){
    FILE *fp=fopen("glyphs.bin","rb");
    if(!fp)return -1;
    u16 first=0;
    if(fread(&first,2,1,fp)!=1){fclose(fp);return -1;}
    rewind(fp);
    bool hangul=first>=0xac00 && first<=0xd7a3;
    CTFontRef fonts[]={
        CTFontCreateWithName(hangul?CFSTR("AppleSDGothicNeo-Medium"):CFSTR("PingFangSC-Medium"),28,nullptr),
        CTFontCreateWithName(hangul?CFSTR("AppleSDGothicNeo-SemiBold"):CFSTR("PingFangSC-Semibold"),28,nullptr)
    };
    CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray();
    CGContextRef ctx=CGBitmapContextCreate(bitmap,2048,2048,8,2048,gray,kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if(!ctx || !fonts[0] || !fonts[1])return -2;
    CGContextSetGrayFillColor(ctx,1,1);
    CGContextSetShouldAntialias(ctx,true);
    CGContextSetShouldSmoothFonts(ctx,false);
    std::map<Rows,int> seen;
    int slot=0;
    u16 ch;
    while(fread(&ch,2,1,fp)==1){
        Rows original;
        if(fread(original.data(),2,11,fp)!=11)return -3;
        for(int bold=0;bold<(hangul?1:2);bold++){
            Rows mask=original;
            if(bold)for(auto &r:mask)r|=(r<<1)&2047;
            int amount=0,y=0;
            for(int r:mask)amount+=__builtin_popcount(r);
            while(y<11 && !mask[y])y++;
            if(amount<12 || y>2 || !mask[y+1])continue;
            int first=__builtin_ctz(mask[y]);
            if(first>9)continue;
            if(slot>=4096)return -4;
            int n=int(glyphs.size());
            if(seen.count(mask)){
                // Unresolvable lookalikes keep the original artwork.
                glyphs[seen[mask]].first=-1;
                continue;
            }
            if(!drawLetter(ctx,fonts[bold],ch,slot))continue;
            seen[mask]=n;
            glyphs.push_back({mask,slot++,first,y});
            lookup[bucket(mask[y]|(mask[y+1]<<11))].push_back(n);
        }
    }
    fclose(fp);
    CGContextRelease(ctx);
    CFRelease(fonts[0]);CFRelease(fonts[1]);
    fp=fopen("detail.bin","rb");
    if(!fp)return -5;
    Tile batch[2048];size_t n,used=0;
    while((n=fread(batch,sizeof(Tile),2048,fp))){
        for(size_t i=0;i<n;i++){
            Tile &t=batch[i];
            if(auto dst=atlas.find(t.key)){*dst=t;used++;}
        }
    }
    fclose(fp);
    if(used<1000000)return -6;
    return slot;
}

Counts hdAnalyze(const u32* src,Pixel* out,int mode){
    if(lastMode==mode && !memcmp(lastScene.data(),src,N*4)){
        memcpy(out,lastOutput.data(),N*sizeof(Pixel));
        return cached;
    }
    Counts metrics={};
    for(int i=0;i<N;i++){
        out[i]={src[i],0,0,0};
        colors[i]=rgb(src[i]);
    }
    if(mode&1){
        match(src);
        fill(src,out);
        metrics.glyphs=(int)found.size();
    }
    if(mode&4){
        bool reuse=lastMode==mode;
        if(reuse)invalidate(src);
        for(int y=1;y<H-1;y++)for(int x=1;x<W-1;x++){
            int idx=W*y+x;
            if(out[idx].type)continue;
            if(reuse && x>=2 && x<W-2 && y>=2 && y<H-2 && !dirty[idx] && !lastOutput[idx].type){
                u32 code=lastOutput[idx].corners;
                out[idx].corners=code;
                if(code){
                    metrics.tiles++;
                    metrics.flags|=patternGroups[idx];
                    if(code&0x0f0f0f0f)metrics.detailed++;
                }
                continue;
            }
            const u16 *p=&colors[idx];
            if(p[0]==p[1]&&p[0]==p[-1]&&p[0]==p[W]&&p[0]==p[-W])continue;
            u64 k=signature(p,W);
            auto t=atlas.find(k);
            if((!t || !t->key) && y>1 && x>1 && x<W-2 && y<H-2){
                u64 topo=shape(p,W);
                if(topo)t=atlas.find(topo);
            }
            if(t && t->key){
                out[idx].corners=t->code|0x80000000u;
                metrics.tiles++;
                patternGroups[idx]=t->groups;
                metrics.flags|=t->groups;
                if(t->code&0x0f0f0f0f)metrics.detailed++;
            }
        }
    }
    lastMode=mode;
    memcpy(lastScene.data(),src,N*4);
    memcpy(lastOutput.data(),out,N*sizeof(Pixel));
    cached=metrics;
    return metrics;
}
