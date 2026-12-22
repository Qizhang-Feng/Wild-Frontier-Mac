#include <metal_stdlib>
using namespace metal;
struct Pixel {uint rgba, corners, type, ink;};
struct Params {uint zoom, mode; int left, top;};
constant int W=400;
constant int H=240;
inline float3 color(uint rgba) { return float3(float(rgba&255),float((rgba>>8)&255),float((rgba>>16)&255)); }
inline float diff(float3 a,float3 b){return dot(abs(a-b),float3(0.26,0.53,0.21));}

// One thread per original pixel. Build up to four opaque subpixel regions.
// Matching source patches can supply longer 5x5 slope hints; composite
// scenery and rain use a local test. Do not average palette entries.
kernel void analyze(device const Pixel* src [[buffer(0)]],
                    device uint* edges [[buffer(1)]],
                    constant Params& cfg [[buffer(2)]],
                    uint2 index [[thread_position_in_grid]]){
    int i=index.y*W+index.x;
    Pixel center=src[i];
    if(!(cfg.mode&2) || center.type || index.x<1 || index.x>=W-1 || index.y<1 || index.y>=H-1){
        edges[i]=0;return;
    }
    float3 c=color(center.rgba);
    uint codes=0;
    for(int k=0;k<4;k++){
        int x=(k&1)?1:-1, y=(k&2)?W:-W;
        float3 a=color(src[i+x].rgba), b=color(src[i+y].rgba);
        float gap=min(diff(a,c),diff(b,c));
        float edge=diff(a,b);
        if(gap<6 || edge>gap*0.69 || src[i+x].type || src[i+y].type)continue;
        float3 north=color(src[i-y].rgba),west=color(src[i-x].rgba);
        if(diff(a,west)<=edge || diff(b,north)<=edge)continue;
        uint code=0;
        if((cfg.mode&4) && (center.corners&0x80000000u)){
            code=(center.corners>>(8*k))&127;
        }else{
            float3 diag=color(src[i+x+y].rgba);
            float3 inner=color(src[i-x-y].rgba);
            float across=diff(diag,a)+diff(diag,b);
            bool line=(diff(c,north)<gap*0.48 || diff(c,west)<gap*0.48 || diff(inner,c)<gap*0.38);
            if(!line && across>gap*0.94)continue;
            if(diff(north,west)<1 && diff(inner,c)>gap && across>gap)continue;
            int strength=across<gap*0.9?4:3;
            if(!line)strength=2;
            code=uint(strength) | (diff(b,diag)<diff(a,diag)?64u:0u);
        }
        codes|=code<<(8*k);
    }
    edges[i]=codes;
}

vertex float4 triangle(uint v [[vertex_id]]){
    return float4(v==2?3.0:-1.0,v==1?3.0:-1.0,0,1);
}
fragment half4 compose(float4 pos [[position]],device const Pixel* src [[buffer(0)]],
                       device const uint* edges [[buffer(1)]],constant Params& cfg [[buffer(2)]],
                       texture2d<float,access::read> glyphs [[texture(0)]]){
    float2 coord=(pos.xy-float2(cfg.left,cfg.top))/float(cfg.zoom);
    if(any(coord<0.0f)||coord.x>=W||coord.y>=H)return half4(0,0,0,1);
    uint i=uint(coord.y)*W+uint(coord.x);
    float2 t=fract(coord);
    Pixel p=src[i];
    float3 c=color(p.rgba);
    if(p.type!=0){
        uint slot=(p.type>>8)-1;
        float2 cell=float2(p.type&15,(p.type>>4)&15);
        uint2 texel=uint2(slot%64,slot/64)*32u+min(uint2(31),uint2((cell+t)*(32.0/11.0)));
        float mask=glyphs.read(texel).r;
        mask=round(mask*4.0)*0.25;
        c=mix(c,color(p.ink),mask);
    }else{
        uint corner=uint(t.x>0.5)+uint(t.y>0.5)*2;
        uint hint=(edges[i]>>(8*corner))&127;
        if(hint&15){
            float2 steps=min(t,1.0-t);
            float a=steps.x*((hint&16)?0.68:1.0);
            float b=steps.y*((hint&32)?0.68:1.0);
            if((a+b)*10.0f<float(hint&15)-0.001 && max(steps.x,steps.y)<0.4999){
                int off=(hint&64)?(corner&2?W:-W):(corner&1?1:-1);
                c=color(src[int(i)+off].rgba);
            }
        }
    }
    return half4(half3(c*(1.0f/255.0f)),1);
}
