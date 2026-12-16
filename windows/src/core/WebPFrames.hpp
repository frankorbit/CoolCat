#pragma once
#include <cstdint>
#include <array>
#include <cstring>
#include <vector>
#include <webp/decode.h>
namespace coolcat { namespace animation {
inline bool verify(const uint8_t* b,size_t len,int w,int h,bool full) {
    int width=0,height=0;
    if(w<=0||h<=0||w>1200||h>840||!WebPGetInfo(b,len,&width,&height)||width!=w||height!=h) return false;
    if(!full) return true;
    std::vector<uint8_t> pixels(size_t(w)*h*4);
    return WebPDecodeBGRAInto(b,len,pixels.data(),pixels.size(),4*w)!=nullptr;
}
// Keep only a few decoded frames. Each window paints synchronously on its own thread.
inline uint8_t* decode(const uint8_t* b,size_t len,int w,int h) {
    struct Cached { std::vector<uint8_t> src,pixels; };
    static thread_local std::array<Cached,7> cache;
    static thread_local size_t next=0;
    if(!verify(b,len,w,h,false)) return nullptr;
    for(auto& entry:cache)
        if(entry.src.size()==len && !memcmp(entry.src.data(),b,len)) return entry.pixels.data();
    auto& entry=cache[next++%cache.size()];
    entry.src.clear();
    entry.pixels.resize(size_t(w)*h*4);
    if(!WebPDecodeBGRAInto(b,len,entry.pixels.data(),entry.pixels.size(),4*w)) return nullptr;
    entry.src.assign(b,b+len);
    return entry.pixels.data();
}
} }
