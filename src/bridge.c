#include "c-api.h"
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#include <stdio.h>
#define strdup _strdup
static const SherpaOnnxWave *read_utf8(const char *path){
    wchar_t name[32768];
    if(!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,name,32768)) return NULL;
    FILE *fp=_wfopen(name,L"rb");
    if(!fp) return NULL;
    fseek(fp,0,SEEK_END);
    long n=ftell(fp);
    rewind(fp);
    char *data=n>0?malloc(n):NULL;
    const SherpaOnnxWave *result=NULL;
    if(data && fread(data,1,n,fp)==(size_t)n)result=SherpaOnnxReadWaveFromBinaryData(data,n);
    free(data);
    fclose(fp);
    return result;
}
#define SherpaOnnxReadWave read_utf8
#endif
typedef const SherpaOnnxWave Wave;
static Wave *wave;
static const SherpaOnnxOfflineRecognizer *asr;
extern void add_turn(void*,float,float,int);

int analyze(const char *file, void *out, int speakers){
    wave=SherpaOnnxReadWave(file);
    if(!wave || wave->sample_rate!=16000 || wave->num_samples<8000) return 0;
    SherpaOnnxOfflineSpeakerDiarizationConfig c={0};
    c.segmentation.pyannote.model="seg.onnx";
    c.segmentation.num_threads=3;
    c.embedding.model="voice.onnx";
    c.embedding.num_threads=3;
    c.clustering.num_clusters=speakers;
    c.clustering.threshold=0.5;
    c.min_duration_on=0.2;
    c.min_duration_off=0.45;
    const SherpaOnnxOfflineSpeakerDiarization *d=SherpaOnnxCreateOfflineSpeakerDiarization(&c);
    if(!d) return 0;
    const SherpaOnnxOfflineSpeakerDiarizationResult *res=SherpaOnnxOfflineSpeakerDiarizationProcess(d,wave->samples,wave->num_samples);
    if(!res)return 0;
    int n=SherpaOnnxOfflineSpeakerDiarizationResultGetNumSegments(res);
    if(n>0){
        const SherpaOnnxOfflineSpeakerDiarizationSegment *p=SherpaOnnxOfflineSpeakerDiarizationResultSortByStartTime(res);
        if(!p)return 0;
        for(int i=0;i<n;i++)add_turn(out,p[i].start,p[i].end,p[i].speaker);
        SherpaOnnxOfflineSpeakerDiarizationDestroySegment(p);
    }
    SherpaOnnxOfflineSpeakerDiarizationDestroyResult(res);
    SherpaOnnxDestroyOfflineSpeakerDiarization(d);
    return wave->num_samples;
}

int load_asr(void){
    SherpaOnnxOfflineRecognizerConfig c={0};
    c.feat_config.sample_rate=16000;
    c.feat_config.feature_dim=80;
    c.model_config.sense_voice.model="asr.onnx";
    c.model_config.sense_voice.use_itn=1;
    c.model_config.sense_voice.language="auto";
    c.model_config.tokens="tokens.txt";
    c.model_config.num_threads=4;
    c.decoding_method="greedy_search";
    asr=SherpaOnnxCreateOfflineRecognizer(&c);
    return asr!=NULL;
}
char *decode(int start,int end){
    if(start<0 || end> wave->num_samples || start>=end)return NULL;
    const SherpaOnnxOfflineStream *s=SherpaOnnxCreateOfflineStream(asr);
    if(!s)return NULL;
    SherpaOnnxAcceptWaveformOffline(s,16000,wave->samples+start,end-start);
    SherpaOnnxDecodeOfflineStream(asr,s);
    const SherpaOnnxOfflineRecognizerResult *r=SherpaOnnxGetOfflineStreamResult(s);
    char *text=r && r->text ? strdup(r->text) : NULL;
    if(r)SherpaOnnxDestroyOfflineRecognizerResult(r);
    SherpaOnnxDestroyOfflineStream(s);
    return text;
}
void release_text(char *text){free(text);}
float energy(int i){
    float sum=0;
    for(int j=i;j<i+1600 && j<wave->num_samples;j++)sum+=wave->samples[j]*wave->samples[j];
    return sum;
}
