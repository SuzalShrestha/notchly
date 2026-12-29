#include "MixIO.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
struct MixGain { _Atomic(float) level; };
MixGain *mixCreate(float gain) {
    MixGain *g = malloc(sizeof(*g));
    if (g) atomic_init(&g->level, gain);
    return g;
}
void mixFree(MixGain *gain) { free(gain); }
void mixSet(MixGain *gain, float value) { atomic_store_explicit(&gain->level,value,memory_order_relaxed); }

// Core Audio supplies native Float32 PCM to the IOProc. No locks, allocation or Swift ARC on this thread.
OSStatus mixRender(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *input,
                   const AudioTimeStamp *inTime, AudioBufferList *output, const AudioTimeStamp *outTime, void *context) {
    if (!input || !output || !context) return noErr;
    float gain = atomic_load_explicit(&((MixGain *)context)->level,memory_order_relaxed);
    unsigned channel = 0;
    for (unsigned b=0; b<output->mNumberBuffers; ++b) {
        AudioBuffer *dst = &output->mBuffers[b];
        if (!dst->mData || !dst->mNumberChannels) continue;
        memset(dst->mData,0,dst->mDataByteSize);
        for (unsigned c=0; c<dst->mNumberChannels && channel<2; ++c,++channel) {
            unsigned i = input->mNumberBuffers == 1 ? 0 : channel;
            if (i>=input->mNumberBuffers) continue;
            const AudioBuffer *src = &input->mBuffers[i];
            unsigned start = i ? 0 : channel;
            if (!src->mData || src->mNumberChannels<=start) continue;
            for (unsigned x=start, y=c; x<src->mDataByteSize/sizeof(float) && y<dst->mDataByteSize/sizeof(float);
                 x+=src->mNumberChannels,y+=dst->mNumberChannels)
                ((float *)dst->mData)[y] = ((const float *)src->mData)[x]*gain;
        }
    }
    return noErr;
}
AudioDeviceIOProc mixCallback(void) { return mixRender; }
