// Mac playback for the original game's music/FX requests. No microphone,
// system volume control, network access or Android mixer is needed.
#include <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
#include <unistd.h>

enum { RATE = 48000, FRAMES = 480, BANK = 96, FIRST_MUSIC = 76, STOP = 127,
       EFFECTS = 8, SLOTS = 64, RATIO = RATE / 8000 };
typedef struct { uint32_t count; unsigned char *data; } Sound;
typedef struct { int id; uint32_t pos; float gain; } Voice;
static Sound clips[BANK];
static Voice music, fx[EFFECTS];
static unsigned channel;
static int nextMusic;
static int events[SLOTS];
static _Atomic unsigned written, taken;
static _Atomic unsigned callbacks, nonzero, mixed, errors;
static bool verify;
static _Atomic bool stopping;

static bool load(const char *name) {
    FILE *fp = fopen(name,"rb");
    char tag[8];
    if(!fp || fread(tag,1,8,fp)!=8 || memcmp(tag,"WF2PCM01",8)) return false;
    for(int i=0;i<BANK;i++) {
        Sound *s=&clips[i];
        if(fread(&s->count,4,1,fp)!=1 || s->count<2 || s->count>800000) return false;
        s->data=malloc(s->count*2);
        if(!s->data || fread(s->data,2,s->count,fp)!=s->count) return false;
    }
    int suffix=fgetc(fp);
    fclose(fp);
    return suffix==EOF;
}
static void reset(void) {
    music=(Voice){-1,0,0}; nextMusic=-1;
    for(int i=0;i<EFFECTS;i++) fx[i]=(Voice){-1,0,0};
    channel=0;
}
static void trigger(int id) {
    if(id==STOP) { nextMusic=-1; return; }
    if(id<0 || id>=BANK) return;
    if(id>=FIRST_MUSIC) {
        nextMusic=id;
        if(music.id<0) music=(Voice){id,0,0};
    } else {
        // Several short effects may overlap. Do not restart the map loop.
        fx[channel++ % EFFECTS]=(Voice){id,0,1.0f};
    }
}
static inline void play(Voice *v,bool loop,float *left,float *right) {
    if(v->id<0) return;
    if(loop) {
        // Fade over 15 ms. Never stack music on a scene change.
        if(v->id!=nextMusic) {
            v->gain-=0.70f/720;
            if(v->gain<=0) {
                *v=(Voice){nextMusic,0,0};
                if(nextMusic<0) return;
            }
        } else if(v->gain<0.70f) v->gain+=0.70f/720;
    }
    Sound *s=&clips[v->id];
    unsigned n=v->pos/RATIO, j=n+1<s->count?n+1:(loop?0:n);
    float f=(float)(v->pos%RATIO)/RATIO;
    const unsigned char *a=s->data+n*2,*b=s->data+j*2;
    float gain=v->gain/128.0f;
    if(!loop) {
        // Short ramps on effects avoid clicks at nonzero endpoints.
        uint32_t leftInClip=s->count*RATIO-v->pos;
        if(v->pos<48) gain*=v->pos/48.f;
        if(leftInClip<96) gain*=leftInClip/96.f;
    }
    *left+=gain*(a[0]-128+f*(b[0]-a[0]));
    *right+=gain*(a[1]-128+f*(b[1]-a[1]));
    if(++v->pos==s->count*RATIO) {
        v->pos=0;
        if(!loop) v->id=-1;
    }
}
static void render(float *samples) {
    unsigned r=atomic_load_explicit(&taken,memory_order_relaxed);
    unsigned w=atomic_load_explicit(&written,memory_order_acquire);
    while(r!=w) trigger(events[r++ % SLOTS]);
    atomic_store_explicit(&taken,r,memory_order_release);
    bool active=false;
    for(int i=0;i<FRAMES;i++) {
        float left=0,right=0;
        play(&music,true,&left,&right);
        for(int j=0;j<EFFECTS;j++) if(fx[j].id>=0) play(&fx[j],false,&left,&right);
        samples[2*i]=fmaxf(-1.f,fminf(1.f,left));
        samples[2*i+1]=fmaxf(-1.f,fminf(1.f,right));
        active|=fabsf(left)+fabsf(right)>0.001f;
    }
    if(verify && active) {
        nonzero++;
        if(music.id>=0) {
            for(int j=0;j<EFFECTS;j++) if(fx[j].id>=0) { mixed++; break; }
        }
    }
}
static void fill(void *ctx,AudioQueueRef queue,AudioQueueBufferRef buf) {
    (void)ctx;
    // AudioQueueStop returns pending buffers to this callback. They belong
    // to the queue being torn down and must not be handed back for playback.
    if(atomic_load(&stopping)) return;
    render(buf->mAudioData);
    buf->mAudioDataByteSize=FRAMES*2*sizeof(float);
    if(atomic_load(&stopping)) return;
    OSStatus status=AudioQueueEnqueueBuffer(queue,buf,0,NULL);
    if(status!=noErr && !(atomic_load(&stopping) &&
       status==kAudioQueueErr_EnqueueDuringReset)) errors++;
    callbacks++;
}
static int test(void) {
    float samples[FRAMES*2];
    for(int i=0;i<BANK;i++) {
        reset(); trigger(i);
        double energy=0;
        for(unsigned n=0;n<clips[i].count*RATIO;n+=FRAMES) {
            render(samples);
            for(int j=0;j<FRAMES*2;j++) {
                if(!(fabsf(samples[j])<=1)) return 4;
                energy+=samples[j]*samples[j];
            }
        }
        if(energy<=0 || (i<FIRST_MUSIC ? fx[0].id!=-1 : music.id!=i)) return 5;
    }
    reset(); trigger(82); render(samples); render(samples);
    trigger(82); render(samples); if(music.pos!=3*FRAMES) return 6;
    trigger(87); render(samples); render(samples); if(music.id!=87) return 7;
    trigger(34); render(samples); if(music.id!=87 || fx[0].id!=34) return 8;
    trigger(STOP); render(samples); render(samples); if(music.id!=-1) return 9;
    printf("96/96 rendered with nonzero samples. Loop, switch, simultaneous FX and stop OK.\n");
    return 0;
}
int main(int argc,char **argv) {
    if(argc<2 || !load(argv[1])) { fprintf(stderr,"Sound bank unavailable\n"); return 2; }
    reset();
    if(argc>2 && !strcmp(argv[2],"--test")) return test();
    verify=argc>2 && !strcmp(argv[2],"--verify");
    AudioStreamBasicDescription format={.mSampleRate=RATE,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagsNativeFloatPacked,.mBytesPerPacket=8,
        .mFramesPerPacket=1,.mBytesPerFrame=8,.mChannelsPerFrame=2,.mBitsPerChannel=32};
    AudioQueueRef queue;
    OSStatus result=AudioQueueNewOutput(&format,fill,NULL,NULL,NULL,0,&queue);
    if(result) {fprintf(stderr,"AudioQueueNewOutput error %d\n",(int)result); return 10;}
    if(verify) AudioQueueSetParameter(queue,kAudioQueueParam_Volume,0.08f);
    for(int i=0;i<3;i++) {
        AudioQueueBufferRef buf;
        if(AudioQueueAllocateBuffer(queue,FRAMES*8,&buf)) return 11;
        fill(NULL,queue,buf);
    }
    result=AudioQueueStart(queue,NULL);
    if(result) {fprintf(stderr,"AudioQueueStart error %d\n",(int)result);return 12;}
    fprintf(stderr,"Mac audio ready (48000 Hz stereo)\n");
    char line[96];
    while(fgets(line,sizeof(line),stdin)) {
        char *end;
        long id=strtol(line,&end,10);
        if(end==line || *end==0 || strspn(end,"\r\n")!=strlen(end)) continue;
        if(id!=STOP && (id<0 || id>=BANK)) continue;
        unsigned w=atomic_load_explicit(&written,memory_order_relaxed);
        if(w-atomic_load_explicit(&taken,memory_order_acquire)==SLOTS) continue;
        events[w%SLOTS]=(int)id;
        atomic_store_explicit(&written,w+1,memory_order_release);
        if(verify) fprintf(stderr,"Event %ld, callbacks %u, nonzero %u, mixed %u\n",
                           id,atomic_load(&callbacks),atomic_load(&nonzero),atomic_load(&mixed));
    }
    atomic_store(&stopping,true);
    if(AudioQueueStop(queue,true)!=noErr) errors++;
    if(AudioQueueDispose(queue,true)!=noErr) errors++;
    fprintf(stderr,"Audio ended. Rendered %u buffers, errors %u\n",atomic_load(&callbacks),atomic_load(&errors));
    if(verify) fprintf(stderr,"Nonzero %u, music + effects %u\n",atomic_load(&nonzero),atomic_load(&mixed));
    return errors?13:0;
}
