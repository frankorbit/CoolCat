#pragma once
#include "../core/AnimationPack.hpp"
#include "../core/ArenaRise.hpp"
#include "../core/WebPFrames.hpp"
#include "CloudVisitWin.hpp"
#include <wincrypt.h>
#include <fstream>
#include <filesystem>
#include <atomic>
#include <thread>
#include <chrono>
namespace coolcat { namespace animation {
namespace fs=std::filesystem;
inline Bytes readFile(const fs::path& file,size_t limit) {
    std::ifstream in(file,std::ios::binary|std::ios::ate);
    if(!in || in.tellg()<=0 || size_t(in.tellg())>limit) return {};
    Bytes b(static_cast<size_t>(in.tellg()));
    in.seekg(0);
    if(!in.read(reinterpret_cast<char*>(b.data()),b.size())) return {};
    return b;
}
inline std::string digest(const Bytes& bytes) {
    HCRYPTPROV provider=0;
    HCRYPTHASH hash=0;
    if(!CryptAcquireContextW(&provider,nullptr,nullptr,PROV_RSA_AES,CRYPT_VERIFYCONTEXT)) return {};
    std::string out;
    BYTE value[32]; DWORD n=32;
    if(CryptCreateHash(provider,CALG_SHA_256,0,0,&hash) &&
        CryptHashData(hash,bytes.data(),DWORD(bytes.size()),0) &&
        CryptGetHashParam(hash,HP_HASHVAL,value,&n,0) && n==32) {
        constexpr char hex[]="0123456789abcdef";
        for(auto v:value){out+=hex[v>>4];out+=hex[v&15];}
    }
    if(hash) CryptDestroyHash(hash);
    CryptReleaseContext(provider,0);
    return out;
}
// Same public catalog as macOS. No session headers, cookies, redirects or peer-provided URLs.
inline Bytes download(const std::string& path,size_t limit) {
    using cloudwin::InternetHandle;
    InternetHandle session(WinHttpOpen(L"CoolCat/1.2.4 Art",WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
        WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0));
    if(!session.value) return {};
    WinHttpSetTimeouts(session.value,3000,3000,4000,5000);
    InternetHandle host(WinHttpConnect(session.value,L"mingbai.ggff.net",INTERNET_DEFAULT_HTTPS_PORT,0));
    if(!host.value) return {};
    const std::wstring route(path.begin(),path.end());
    InternetHandle request(WinHttpOpenRequest(host.value,L"GET",route.c_str(),nullptr,WINHTTP_NO_REFERER,
        WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE));
    auto h=request.value;
    DWORD disable=WINHTTP_DISABLE_COOKIES|WINHTTP_DISABLE_REDIRECTS;
    if(!h || !WinHttpSetOption(h,WINHTTP_OPTION_DISABLE_FEATURE,&disable,sizeof(disable)) ||
       !WinHttpSendRequest(h,WINHTTP_NO_ADDITIONAL_HEADERS,0,WINHTTP_NO_REQUEST_DATA,0,0,0) ||
       !WinHttpReceiveResponse(h,nullptr)) return {};
    DWORD status=0,size=sizeof(status);
    if(!WinHttpQueryHeaders(h,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,nullptr,&status,&size,nullptr)||status!=200) return {};
    Bytes data;
    unsigned char chunk[32768];
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::seconds(45);
    while(std::chrono::steady_clock::now()<deadline) {
        DWORD n=0;
        if(!WinHttpReadData(h,chunk,sizeof(chunk),&n) || data.size()+n>limit) return {};
        if(!n) return data;
        data.insert(data.end(),chunk,chunk+n);
    }
    return {};
}
inline bool saveAtomic(fs::path dest,const Bytes& data) {
    std::error_code ec;
    fs::create_directories(dest.parent_path(),ec);
    if(ec) return false;
    fs::path tmp=dest; tmp+=L".new";
    std::ofstream out(tmp,std::ios::binary|std::ios::trunc);
    if(!out.write(reinterpret_cast<const char*>(data.data()),data.size())) return false;
    out.close();
    return out && MoveFileExW(tmp.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);
}
class Store {
    fs::path root,cache;
    std::thread worker;
    std::atomic<bool> running{false},stop{false};
    ULONGLONG next=0;
    void load(int kind,const fs::path& dir,bool online) {
        std::string remote=kind==1?"/static/pet-packs/v1/":"/static/arena-packs/v1/";
        Bytes index=online?download(remote+"index.json",131072):readFile(dir/"index.json",131072);
        if(index.empty()||stop) return;
        auto j=Json::parse(std::string_view(reinterpret_cast<const char*>(index.data()),index.size()));
        if(!j) return;
        // Fetch only built-in, supported identities. Never construct URLs from a visitor card.
        for(const auto* id:{"siamese-v2","calico-v2"}) {
            if(stop) return;
            loadEntry(kind,dir,online,remote,index,id,field(*j,id));
        }
    }
    void loadEntry(int kind,const fs::path& dir,bool online,const std::string& remote,
                   const Bytes& index,const std::string& id,const Json& entry) {
        auto sha=str(entry,"sha256");
        int length=num(entry,"bytes"), revision=num(entry,"revision");
        if(length<12||length>16*1024*1024||revision<1||sha.size()!=64||
           sha.find_first_not_of("0123456789abcdef")!=std::string::npos) return;
        auto old=library.get(kind,id);
        if(old && old->revision>=revision) return;
        const std::string file=sha+".ccpack";
        auto data=online?download(remote+file,length):readFile(dir/file,length);
        if(stop||data.size()!=size_t(length)||digest(data)!=sha) return;
        auto parsed=Pack::parse(std::move(data),kind,id,verify,online||dir.parent_path()==cache,sha);
        if(!parsed||parsed->revision!=revision||stop) return;
        if(online&&!cache.empty()) {
            if(!saveAtomic(dir/file,parsed->bytes)||!saveAtomic(dir/"index.json",index)) return;
        }
        library.install(std::move(parsed));
    }
public:
    ~Store() { stop=true; if(worker.joinable()) worker.join(); }
    void init() {
        wchar_t path[32768];
        auto n=GetModuleFileNameW(nullptr,path,32768);
        if(!n||n>=32768) return;
        root=fs::path(path).parent_path()/"Resources";
        for(size_t i=0;i<ArenaRise::titles.size();++i)
            ArenaRise::titles[i]=readFile(root/"ArenaTitles"/(std::to_string(i)+".webp"),512u<<10);
        ArenaRise::load=[file=root/"Rise.ccr"] { return readFile(file,40u<<20); };
        n=GetEnvironmentVariableW(L"LOCALAPPDATA",path,32768);
        if(n && n<32768) cache=fs::path(path)/"CoolCat"/"AnimationCache"/"v1";
        for(int k:{1,2}) load(k,root/(k==1?"VisitPacks":"ArenaPacks"),false);
        start(false);
    }
    void start(bool online) {
        if(running||GetTickCount64()<next) return;
        if(worker.joinable()) worker.join();
        next=online?GetTickCount64()+900000:0;
        running=true;
        worker=std::thread([this,online]{
            try {
                for(int k:{1,2}) {
                    if(stop) break;
                    auto dir=cache/(k==1?"VisitPacks":"ArenaPacks");
                    if(online||!cache.empty()) load(k,dir,online);
                }
            } catch(const std::exception&) { /* retain the last known-good pack */ }
            running=false;
        });
    }
};
inline Store store;
} }
