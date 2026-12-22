#include "Enhance.h"
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <chrono>
#include <cstdio>
using namespace std::chrono;
static uint32_t src[96000];
static Pixel out[96000], test[96000];
static unsigned char atlas[2048*2048];
int main(int argc,char**argv){
    int count=hdPrepare(atlas);
    printf("Templates %d\n",count);
    if(count<0)return 2;
    for(int n=1;n<argc;n++){
        auto url=CFURLCreateFromFileSystemRepresentation(nullptr,(uint8_t*)argv[n],strlen(argv[n]),0);
        auto r=CGImageSourceCreateWithURL(url,0);
        if(!r)return 3;
        auto image=CGImageSourceCreateImageAtIndex(r,0,0);
        if(CGImageGetWidth(image)!=400 || CGImageGetHeight(image)!=240)continue;
        auto cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        auto ctx=CGBitmapContextCreate(src,400,240,8,1600,cs,kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(ctx,CGRectMake(0,0,400,240),image);
        auto a=steady_clock::now();Counts stats;
        for(int i=0;i<30;i++){src[0]^=1; stats=hdAnalyze(src,out,7);}
        double ms=duration<double,std::milli>(steady_clock::now()-a).count()/30;
        printf("%s %d glyphs %d asset hits %d detailed, groups %02x %.2fms\n",argv[n],stats.glyphs,stats.tiles,stats.detailed,stats.flags,ms);
        // Exercise moving tiles, a changing label and pixels near the border.
        // A mode switch forces a cold render which must match the cached path.
        for(int i=0;i<8;i++){
            src[(i*12289)%96000]^=0x00ff08f8;
            for(int y=0;y<20;y++)for(int x=0;x<20;x++)
                src[(y+37)*400+x+110+i]^=0x0000f8fc;
            hdAnalyze(src,out,7);
            hdAnalyze(src,test,0);
            hdAnalyze(src,test,7);
            if(memcmp(out,test,sizeof(out)))return 7;
        }
        CFRelease(ctx); CFRelease(cs);CFRelease(image);CFRelease(r);CFRelease(url);
    }
}
