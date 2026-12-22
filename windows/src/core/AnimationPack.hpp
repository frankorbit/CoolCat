#pragma once
#include "Canvas.hpp"
#include "Json.hpp"
#include <map>
#include <array>
#include <memory>
#include <mutex>
#include <string>
#include <vector>
#include <algorithm>
#include <optional>
#include <cmath>
#include <cstdint>

// Decoding is supplied by the platform. No network or file I/O on the drawing path.
namespace coolcat { namespace animation {
using Bytes=std::vector<unsigned char>;
inline const Json& field(const Json& j,const std::string& k) {
    static const Json empty;
    const auto* p=j.find(k); return p ? *p : empty;
}
inline std::string str(const Json& j,const std::string& k) {
    auto p=field(j,k).asString(); return p ? *p : "";
}
inline int num(const Json& j,const std::string& k,int missing=0) {
    return field(j,k).asInt().value_or(missing);
}
inline bool token(const std::string& s) {
    return !s.empty() && s.size()<=64 && s.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")==std::string::npos;
}
// Swift Codable represents optional PCM samples and WebP icons as Base64.
inline bool skillData(const Json& j,const char* key,size_t limit,Bytes& out) {
    auto field=j.find(key);
    if(!field || field->isNull()) return true;
    auto text=field->asString();
    if(!text || text->empty() || text->size()%4 || text->size()>4*((limit+2)/3)) return false;
    constexpr std::string_view alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    uint32_t bits=0;
    unsigned used=0,pad=0;
    for(char c:*text) {
        if(c=='=') { if(++pad>2) return false; continue; }
        auto digit=alphabet.find(c);
        if(pad || digit==alphabet.npos) return false;
        bits=(bits<<6)|uint32_t(digit);
        used+=6;
        if(used>=8) {used-=8;out.push_back(uint8_t(bits>>used));}
    }
    return used==2*pad && out.size()<=limit && (bits&((1u<<used)-1))==0;
}
struct Skill {
    std::string id,slot,front,back,title;
    int contact=0, chance=100,damageWeight=100;
    Bytes icon,pcm;
    bool closeUp=false;
    std::vector<std::array<int,10>> anchors;
};
struct Frame {
    size_t offset=0, length=0;
    std::map<std::string,Affine> marks;
};
struct Pack {
    using Ptr=std::shared_ptr<const Pack>;
    Bytes bytes;
    std::string sha256;
    int width=0,height=0,revision=0,format=0;
    double walkStride=59.28,runStride=163.8;
    std::string id;
    std::map<std::string,std::vector<Frame>> clips;
    std::vector<Skill> skills;
    using Probe=bool (*)(const unsigned char*,size_t,int,int,bool);
    static Ptr parse(Bytes data,int expected,const std::string& identity,Probe probe,bool full=false,std::string digest={}) {
        bool desktop=expected==3;
        if(data.size()<12 || data.size()>(desktop?160u:16u)*1024*1024 || !probe) return {};
        size_t n=0;
        for(int i=0;i<4;i++) n=n*256+data[i];
        if(n>data.size()-4 || n>(desktop?8u*1024:64u)*1024) return {};
        auto header=Json::parse(std::string_view(reinterpret_cast<const char*>(data.data()+4),n));
        if(!header) return {};
        const auto& h=*header;
        auto p=std::make_shared<Pack>();
        p->sha256=std::move(digest);
        p->format=num(h,"format"); p->id=str(h,"id"); p->revision=num(h,"revision");
        p->width=num(h,"size"); p->height=num(h,"height",p->width);
        if(p->format!=expected || !token(identity) || identity!=p->id || p->revision<=0) return {};
        if(expected==1) {
            p->walkStride=field(h,"walkStride").asDouble().value_or(0);
            p->runStride=field(h,"runStride").asDouble().value_or(0);
            if(p->width<128 || p->width>512 || h.find("height") || h.find("skills") || p->height!=p->width || !(p->walkStride>=8 && p->walkStride<=512 && p->runStride>=8 && p->runStride<=512)) return {};
        } else if(expected==2) {
            if(p->width!=1200 || p->height!=840) return {};
        } else if(!desktop || p->width!=540 || p->height!=480) return {};
        auto list=field(h,"clips").asObject();
        if(!list || list->empty() || list->size()>(desktop?1024u:40u)) return {};
        size_t pos=n+4,total=0;
        for(const auto& kv:*list) {
            auto a=kv.second.asArray();
            if(!token(kv.first)||!a||a->empty()||a->size()>100||kv.first.size()>32||p->clips.count(kv.first)) return {};
            auto& frames=p->clips[kv.first];
            for(const auto& len:*a) {
                int size=len.asInt().value_or(0);
                if(size<16 || size>524288 || ++total>(desktop?12000u:(expected==2?600u:1000u))) return {};
                frames.push_back({0,static_cast<size_t>(size),{}});
            }
        }
        auto take=[&](Frame& f) {
            if(f.length>data.size()-pos || !probe(data.data()+pos,f.length,p->width,p->height,full)) return false;
            f.offset=pos; pos+=f.length; return true;
        };
        if(desktop) {
            auto order=field(h,"order").asArray();
            if(!order || order->size()!=total) return {};
            std::map<std::string,size_t> index;
            // Only bundled desktop packs can reference a previously verified raster.
            const auto* reuse=field(h,"reuse").asArray();
            if(h.find("reuse") && (!reuse || reuse->size()!=total || p->revision<2)) return {};
            std::vector<const Frame*> previous;
            previous.reserve(total);
            for(const auto& name:*order) {
                auto s=name.asString();
                if(!s || !p->clips.count(*s)) return {};
                auto& frames=p->clips.at(*s);
                auto i=index[*s]++;
                if(i>=frames.size()) return {};
                auto& frame=frames[i];
                int ref=reuse ? (*reuse)[previous.size()].asInt().value_or(-1) : 0;
                if(ref<0 || size_t(ref)>previous.size()) return {};
                if(ref) {
                    const auto& source=*previous[ref-1];
                    if(source.length!=frame.length) return {};
                    frame.offset=source.offset;
                } else if(!take(frame)) return {};
                previous.push_back(&frame);
            }
            if(auto marks=field(h,"marks").asObject()) for(const auto& entry:*marks) {
                auto rows=entry.second.asArray();
                if(!p->clips.count(entry.first)||!rows) return {};
                auto& frames=p->clips.at(entry.first);
                if(rows->size()>frames.size()) return {};
                for(size_t i=0;i<rows->size();++i) {
                    auto m=(*rows)[i].asObject(); if(!m) return {};
                    for(const auto& pair:*m) {
                        auto v=pair.second.asArray(); if(!v || v->size()!=6) return {};
                        float x[6]; for(int k=0;k<6;k++) {
                            x[k]=float((*v)[k].asDouble().value_or(1e9)); if(!(std::abs(x[k])<4096)) return {};
                        }
                        frames[i].marks[pair.first]={x[0],x[1],x[2],x[3],x[4],x[5]};
                    }
                }
            }
        } else {
            for(auto& kv:p->clips) for(auto& f:kv.second) if(!take(f)) return {};
        }
        if(pos!=data.size()) return {};
        if(expected==1) for(auto key:{"stand","run","walk"}) if(!p->clips.count(key)) return {};
        if(expected==2) {
            auto specs=field(h,"skills").asArray();
            if(!specs || specs->empty() || specs->size()>20) return {};
            for(const auto& j:*specs) {
                Skill s;
                s.id=str(j,"id"); s.title=str(j,"title"); s.front=str(j,"front"); s.back=str(j,"back");
                s.closeUp=field(j,"closeUp").asBool().value_or(false);
                s.slot=str(j,"slot"); s.contact=num(j,"contact"); s.chance=num(j,"chance",100);
                s.damageWeight=num(j,"damageWeight",100);
                if(s.damageWeight<25||s.damageWeight>400 || !skillData(j,"icon",8192,s.icon) ||
                   !skillData(j,"pcm",16000,s.pcm) || s.pcm.size()%2) return {};
                if(!s.icon.empty() && (s.icon.size()<16 || !probe(s.icon.data(),s.icon.size(),64,64,true))) return {};
                if(!token(s.id)||s.title.empty()||s.title.size()>30||!p->clips.count(s.front)||
                   (s.slot!="attack"&&s.slot!="finish"&&s.slot!="opening")||s.chance<0||s.chance>100) return {};
                for(const auto& prev:p->skills) if(prev.id==s.id) return {};
                auto count=p->clips.at(s.front).size();
                if(s.contact<1||size_t(s.contact)>=count-1||(!s.back.empty()&&(!p->clips.count(s.back)||p->clips.at(s.back).size()!=count))) return {};
                if(auto anchors=field(j,"anchors").asArray()) {
                    if(anchors->size()!=count) return {};
                    for(const auto& a:*anchors) {
                        auto row=a.asArray(); if(!row||row->size()!=10) return {};
                        std::array<int,10> values{};
                        for(int k=0;k<10;k++) {
                            int v=(*row)[k].asInt().value_or(99999);
                            if(v < -16000 || v>16000 || (k==8 && (v<1||v>1200))) return {};
                            values[k]=v;
                        }
                        s.anchors.push_back(values);
                    }
                }
                p->skills.push_back(std::move(s));
            }
        }
        p->bytes=std::move(data);
        return p;
    }
    const Frame* frame(const std::string& key,double progress=0,bool loop=false) const {
        auto it=clips.find(key);
        if(it==clips.end() || !std::isfinite(progress)) return nullptr;
        const auto& seq=it->second;
        size_t index=loop ? size_t((progress-std::floor(progress))*seq.size())%seq.size()
                          : size_t(std::round(std::clamp(progress,0.0,1.0)*(seq.size()-1)));
        return &seq[index];
    }
    bool paint(Canvas& c,const Frame* f,Rect r) const {
        return f && c.drawWebP(bytes.data()+f->offset,f->length,width,height,r);
    }
};
class Library {
    std::mutex mutex;
    std::map<std::pair<int,std::string>,Pack::Ptr> store;
public:
    Pack::Ptr get(int kind,const std::string& id="siamese-v2") {
        std::lock_guard<std::mutex> guard(mutex);
        auto it=store.find({kind,id});
        return it==store.end()? nullptr : it->second;
    }
    bool install(Pack::Ptr p) {
        if(!p) return false;
        std::lock_guard<std::mutex> guard(mutex);
        auto& cur=store[{p->format,p->id}];
        if(cur && cur->revision>=p->revision) return false;
        cur=std::move(p); return true;
    }
};
inline Library library;
} }
