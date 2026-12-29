// Synthetic Core Audio buffers only. No hardware, apps or permissions.
#include "MixIO.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    float pcm[] = {1,-1,0.5,-0.5}, out[4] = {0};
    AudioBufferList input = {1,{{2,sizeof(pcm),pcm}}}, output = {1,{{2,sizeof(out),out}}};
    MixGain *gain = mixCreate(0.5f);
    assert(gain);
    mixRender(0,NULL,&input,NULL,&output,NULL,gain);
    assert(out[0]==0.5f && out[1]==-0.5f && out[2]==0.25f && out[3]==-0.25f);
    mixSet(gain,0);
    mixRender(0,NULL,&input,NULL,&output,NULL,gain);
    assert(!out[0] && !out[1] && !out[2] && !out[3]);
    mixFree(gain);
    puts("mix buffers: stereo gain and silence passed");
}
