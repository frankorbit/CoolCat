#pragma once
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <memory>
#include "../core/CharacterSprites.hpp"
#include "GdiplusCanvas.hpp"
namespace coolcat {
struct CharacterSpritesWin {
    static CanvasImage wrap(std::shared_ptr<Gdiplus::Bitmap> bitmap){
        if(!bitmap||bitmap->GetLastStatus()!=Gdiplus::Ok)return {};
        return {int(bitmap->GetWidth()),int(bitmap->GetHeight()),bitmap};
    }
    static void install(){
        CharacterSprites::load=[](const std::string& name,bool keyed)->CanvasImage {
            const int id=name=="chi-atlas.png"?301:name=="xiaohei-cat-v2.png"?302:name=="xiaohei-human-v2.png"?303:name=="nailong-atlas.png"?304:name=="siamese-mocha-atlas.png"?305:name=="shiro-atlas.png"?306:0;
            if(!id)return {};
            const auto module=GetModuleHandleW(nullptr);
            auto resource=FindResourceW(module,MAKEINTRESOURCEW(id),RT_RCDATA);
            if(!resource)return {};
            const DWORD size=SizeofResource(module,resource);
            const void* bytes=LockResource(LoadResource(module,resource));
            if(!bytes||!size)return {};
            HGLOBAL memory=GlobalAlloc(GMEM_MOVEABLE,size);
            if(!memory)return {};
            void* target=GlobalLock(memory);
            if(!target){GlobalFree(memory);return {};}
            memcpy(target,bytes,size);GlobalUnlock(memory);
            IStream* stream=nullptr;
            if(FAILED(CreateStreamOnHGlobal(memory,TRUE,&stream))){GlobalFree(memory);return {};}
            std::shared_ptr<Gdiplus::Bitmap> bitmap;
            {
                std::unique_ptr<Gdiplus::Bitmap> source(Gdiplus::Bitmap::FromStream(stream));
                if(source&&source->GetLastStatus()==Gdiplus::Ok)
                    bitmap.reset(source->Clone(0,0,INT(source->GetWidth()),INT(source->GetHeight()),PixelFormat32bppARGB));
            }
            stream->Release();
            if(!bitmap||bitmap->GetLastStatus()!=Gdiplus::Ok)return {};
            if(keyed){
                Gdiplus::Rect rect(0,0,INT(bitmap->GetWidth()),INT(bitmap->GetHeight()));
                Gdiplus::BitmapData data{};
                if(bitmap->LockBits(&rect,Gdiplus::ImageLockModeRead|Gdiplus::ImageLockModeWrite,PixelFormat32bppARGB,&data)!=Gdiplus::Ok)return {};
                for(UINT y=0;y<data.Height;++y){
                    auto row=static_cast<unsigned char*>(data.Scan0)+ptrdiff_t(y)*data.Stride;
                    for(UINT x=0;x<data.Width;++x){auto p=row+x*4;
                        if(name=="nailong-atlas.png" ? (int(p[2])>int(p[1])+40&&int(p[0])>int(p[1])+30) : (int(p[1])>int(p[2])+30&&int(p[1])>int(p[0])+30))p[0]=p[1]=p[2]=p[3]=0;
                    }
                }
                bitmap->UnlockBits(&data);
            }
            return wrap(bitmap);
        };
        CharacterSprites::crop=[](const CanvasImage& source,Rect rect)->CanvasImage {
            auto bitmap=const_cast<Gdiplus::Bitmap*>(static_cast<const Gdiplus::Bitmap*>(source.handle.get()));
            if(!bitmap)return {};
            int x=int(rect.x),y=int(rect.y),w=int(rect.width),h=int(rect.height);
            if(x<0||y<0||w<=0||h<=0||x+w>source.width||y+h>source.height)return {};
            return wrap(std::shared_ptr<Gdiplus::Bitmap>(bitmap->Clone(x,y,w,h,PixelFormat32bppPARGB)));
        };
        CharacterSprites::drawImage=[](Canvas& canvas,const CanvasImage& image,Rect rect){
            auto target=dynamic_cast<GdiplusCanvas*>(&canvas);
            auto bitmap=const_cast<Gdiplus::Bitmap*>(static_cast<const Gdiplus::Bitmap*>(image.handle.get()));
            if(target&&bitmap)target->drawBitmap(*bitmap,rect);
        };
    }
};
} // namespace coolcat
