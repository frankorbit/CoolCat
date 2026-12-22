#pragma once
#include <windows.h>
#include <mmsystem.h>
#include "../core/ArenaScene.hpp"
namespace coolcat {
class ArenaSound {
    // Keep short mono clips separate from the background track. Attenuate
    // samples locally, leaving the user's mixer and system volume untouched.
    HWAVEOUT effect_=nullptr;
    WAVEHDR header_{};
    std::vector<int16_t> samples_;
    double lastSkillTime_=-1;
public:
    ArenaSound()=default;
    ArenaSound(const ArenaSound&)=delete;
    ArenaSound& operator=(const ArenaSound&)=delete;
    ~ArenaSound(){stopSkill();}
    void advance(const ArenaScene& scene,const ArenaMatch& match,double raw) {
        const double t=match.script.playbackTime(raw);
        if(auto skill=scene.soundAt(match,lastSkillTime_,t)) playSkill(skill->pcm);
        lastSkillTime_=t;
    }
    void stopSkill() {
        if(!effect_) return;
        waveOutReset(effect_);
        if(header_.dwFlags&WHDR_PREPARED) waveOutUnprepareHeader(effect_,&header_,sizeof(header_));
        waveOutClose(effect_);
        effect_=nullptr;
        header_={};
    }
    void playSkill(const animation::Bytes& bytes) {
        if(bytes.size()<2 || bytes.size()>16000 || bytes.size()%2) return;
        stopSkill();
        WAVEFORMATEX format{WAVE_FORMAT_PCM,1,16000,32000,2,16,0};
        if(waveOutOpen(&effect_,WAVE_MAPPER,&format,0,0,CALLBACK_NULL)!=MMSYSERR_NOERROR) {
            effect_=nullptr;return;
        }
        samples_.resize(bytes.size()/2);
        for(size_t i=0;i<samples_.size();++i)
            samples_[i]=int16_t(bytes[2*i]|(bytes[2*i+1]<<8))/4;
        header_.lpData=reinterpret_cast<LPSTR>(samples_.data());
        header_.dwBufferLength=DWORD(bytes.size());
        if(waveOutPrepareHeader(effect_,&header_,sizeof(header_))!=MMSYSERR_NOERROR ||
           waveOutWrite(effect_,&header_,sizeof(header_))!=MMSYSERR_NOERROR) stopSkill();
    }
};
}
