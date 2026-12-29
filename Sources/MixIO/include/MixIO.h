#include <CoreAudio/CoreAudio.h>
typedef struct MixGain MixGain;
MixGain *mixCreate(float gain);
void mixFree(MixGain *gain);
void mixSet(MixGain *gain, float value);
OSStatus mixRender(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *input,
                   const AudioTimeStamp *inTime, AudioBufferList *output, const AudioTimeStamp *outTime, void *context);
AudioDeviceIOProc mixCallback(void);
