// Build source-derived coverage for all sprite banks. Transparent regions are
// left for the live compositor, which can see the background behind each sprite.
#include "Tiles.hpp"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cassert>
using namespace tiles;
static int distance565(int a,int b){
    return 3*abs((a>>11)-(b>>11))+2*abs(((a>>5)&63)-((b>>5)&63))+2*abs((a&31)-(b&31));
}
static int corner(const u16 *p,int sx,int sy,int group){
    const int c=*p, a=p[sx], b=p[sy], d=p[sx+sy], left=p[-sx], up=p[-sy];
    // Preserve tiny highlights and thin lines. Use the extended neighbourhood
    // from the source, never another actor or an overlaid label.
    const int gap=std::min(distance565(c,a),distance565(c,b));
    int edge=distance565(a,b);
    if(gap<6 || edge*2>gap+3 || distance565(a,left)<=edge || distance565(b,up)<=edge) return 0;
    auto near=[](int a,int b){return distance565(a,b)<=8;};
    int alongX=near(c,p[sx-sy])+near(c,p[2*sx-sy])+near(a,p[2*sx]);
    int alongY=near(c,p[sy-sx])+near(c,p[2*sy-sx])+near(b,p[2*sy]);
    bool joins=near(d,a)||near(d,b);
    bool spine=near(c,left)||near(c,up)||near(c,p[-sx-sy]);
    if(!spine && !alongX && !alongY)return 0;
    int depth=joins?5:3;
    if(alongX>=2 && alongY>=2 && spine)depth++;
    if(!spine || (group==4 && gap>95))depth--;
    if(group==5 || group==6)depth+=(edge<=4 && joins && gap>18);
    // Bits 4 and 5 tilt a two-step stair only with corroborating outer texels.
    int tilt=0;
    if(alongX>=alongY+2 && near(c,up))tilt=0x10;
    if(alongY>=alongX+2 && near(c,left))tilt=0x20;
    bool useY=distance565(b,d)<distance565(a,d);
    return std::clamp(depth,2,7) | tilt | (useY?0x40:0);
}
static void bake(Directory& db,const std::vector<u16>& pix,int w,int h,int group){
    for(int y=2;y<h-2;y++) for(int x=2;x<w-2;x++){
        const u16 *p=&pix[y*w+x];
        if(*p==0x2484 || (*p==p[1]&&*p==p[-1]&&*p==p[w]&&*p==p[-w]))continue;
        u64 hash=signature(p,w);

        u32 code=0;
        for(int k=0;k<4;k++){
            code|=u32(corner(p,k&1?1:-1,k&2?w:-w,group))<<(8*k);
        }
        auto store=[&](u64 key){
            if(!key)return;
            auto slot=db.find(key);
            if(!slot)return;
            if(!slot->key)*slot={key,code,1u<<group};
            else{
                slot->groups|=1u<<group;
                // Resolve an ambiguous corner conservatively. No averaging.
                if(slot->code!=code)for(int i=0;i<4;i++){
                    unsigned shift=8*i, a=(slot->code>>shift)&255, b=(code>>shift)&255;
                    if((a&15)>(b&15))slot->code=(slot->code&~(255u<<shift))|(b<<shift);
                }
            }
        };
        store(hash);
        store(shape(p,w));
    }
}
int main(){
    FILE* fp=fopen("banks.dat","rb");
    if(!fp)return 2;
    Directory db;
    unsigned frames=0;
    for(;;){
        uint32_t length;
        if(fread(&length,4,1,fp)!=1)break;
        int group=fgetc(fp),depth=fgetc(fp);
        assert(length>7 && length<1048576 && group>=1 && group<=7);
        std::vector<uint8_t> frame(length);
        if(fread(frame.data(),1,length,fp)!=length)return 3;
        auto d=frame.data();
        int w=d[0]+256*d[1],h=d[2]+256*d[3],colors=1+d[4];
        u16 pal[256]={};
        for(int j=0;j<colors;j++)pal[j]=rgb(d[5+3*j]|(d[6+3*j]<<8)|(d[7+3*j]<<16));
        int pitch=(w*depth+7)/8;
        assert(5+3*colors+h*pitch==length);
        d+=5+3*colors;
        std::vector<u16> pix(w*h);
        for(int y=0;y<h;y++)for(int x=0;x<w;x++){
            int shift=8-depth-(x*depth%8);
            int idx=(d[y*pitch+x*depth/8]>>shift)&((1<<depth)-1);
            assert(idx<colors);
            pix[y*w+x]=pal[idx];
        }
        bake(db,pix,w,h,group);
        if(group<=3 || group==7){
            for(int y=0;y<h;y++)std::reverse(pix.begin()+y*w,pix.begin()+(y+1)*w);
            bake(db,pix,w,h,group);
        }
        frames++;
    }
    fclose(fp);
    if(frames!=4790)return 4;
    fp=fopen("detail.bin","wb");if(!fp)return 5;
    unsigned count=0,active=0;
    for(unsigned i=0;i<slots;i++){
        const Tile& t=db.table[i];
        if(!t.key)continue;
        if(fwrite(&t,sizeof(t),1,fp)!=1)return 6;
        count++;active+=!!(t.code&0x0f0f0f0f);
    }
    fclose(fp);
    printf("%d sprites, %d indexed patterns, %d with subpixel coverage\n",frames,count,active);
}
