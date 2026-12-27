#pragma once
#include "base.h"

namespace gp=Gdiplus;
using Color32=unsigned;
struct Box {
    float x,y,w,h;
    float cx() const { return x+w*.5f; }
    float cy() const { return y+h*.5f; }
    Box pad(float d) const { return {x+d,y+d,w-2*d,h-2*d}; }
    bool has(float a,float b) const {return a>=x&&a<x+w&&b>=y&&b<y+h;}
};
struct Palette {
    bool dark;
    Color32 paper,ink,sub,quiet,rule,panel,soft,accent,signal,rim,hover,folder;
    explicit Palette(bool d):dark(d),
      paper(d?0xff19191a:0xfffbfaf8),ink(d?0xfff1f0ef:0xff232224),sub(d?0xffc3c2c3:0xff59585b),
      quiet(d?0xffaaa9aa:0xff706e70),rule(d?0xff353537:0xffe9e7e5),panel(d?0xff29292b:0xffffffff),
      soft(d?0xff482e27:0xfffcede7),accent(d?0xffff9872:0xffb42e0e),signal(d?0xffff7448:0xfff75024),
      rim(d?0xff674036:0xffffcabb),hover(d?0xff2e2e30:0xfff0eeec),folder(d?0xff69abff:0xff489aff) {}
};
struct BitmapBuffer {
    HDC dc=nullptr;
    HBITMAP bmp=nullptr,old=nullptr;
    uint32_t* pixels=nullptr;
    int width=0,height=0;
    void freeSurface(){
        if(dc){SelectObject(dc,old); DeleteObject(bmp);DeleteDC(dc);}
        dc=nullptr;pixels=nullptr;width=height=0;
    }
    bool ensure(int w,int h) {
        if(w==width&&h==height&&dc) return true;
        freeSurface();
        if(w<1||h<1||uint64_t(w)*h>40000000) return false;
        BITMAPINFO info{};auto& a=info.bmiHeader;a.biSize=sizeof(a);
        a.biWidth=w;a.biHeight=-h;a.biPlanes=1;a.biBitCount=32;a.biCompression=BI_RGB;
        dc=CreateCompatibleDC(nullptr);if(!dc) return false;
        bmp=CreateDIBSection(dc,&info,DIB_RGB_COLORS,(void**)&pixels,nullptr,0);
        if(!bmp){freeSurface();return false;}
        old=(HBITMAP)SelectObject(dc,bmp);
        width=w;height=h;return true;
    }
    ~BitmapBuffer(){freeSurface();}
    void png(const Path& out) {
        CLSID id{0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        gp::Bitmap shot(width,height,width*4,PixelFormat32bppRGB,(BYTE*)pixels);
        require(shot.Save(out.c_str(),&id,nullptr)==gp::Ok,"PNG capture");
    }
};
struct Canvas: Palette {
    BitmapBuffer& surface;
    gp::Graphics g;
    float scale,W,H;
    bool transparent;
    map<int,std::unique_ptr<gp::Font>> fonts;
    Canvas(BitmapBuffer& b,bool dark,float dpi,bool glass):Palette(dark),surface(b),g(b.dc),scale(dpi),W(b.width/dpi),H(b.height/dpi),transparent(glass) {
        g.SetPageUnit(gp::UnitPixel);g.ScaleTransform(scale,scale);
        g.SetSmoothingMode(gp::SmoothingModeAntiAlias);
        g.SetTextRenderingHint(gp::TextRenderingHintAntiAliasGridFit);
        g.Clear(gp::Color(paper));
    }
    void rect(Box b,float r,Color32 fill,Color32 edge=0,float stroke=1) {
        if(b.w<=0||b.h<=0) return;
        gp::GraphicsPath path;
        float d=min(r*2,min(b.w,b.h)), x=b.x,y=b.y, right=x+b.w-d,bottom=y+b.h-d;
        if(d<.1f) path.AddRectangle(gp::RectF(x,y,b.w,b.h));
        else {
            path.AddArc(x,y,d,d,180.f,90.f);path.AddArc(right,y,d,d,270.f,90.f);
            path.AddArc(right,bottom,d,d,0.f,90.f);path.AddArc(x,bottom,d,d,90.f,90.f);
            path.CloseFigure();
        }
        if(fill){gp::SolidBrush brush{gp::Color(fill)};g.FillPath(&brush,&path);}
        if(edge){gp::Pen pen(gp::Color(edge),stroke);g.DrawPath(&pen,&path);}
    }
    void line(float x,float y,float x1,float y1,Color32 color,float size=1.5f) {
        gp::Pen p(gp::Color(color),size);p.SetLineCap(gp::LineCapRound,gp::LineCapRound,gp::DashCapRound);g.DrawLine(&p,x,y,x1,y1);
    }
    void text(const S& value,Box b,int size=14,Color32 color=0,bool bold=false,int align=0,bool wrap=false) {
        if(value.empty()||b.w<2||b.h<2) return;
        bool latin=std::all_of(value.begin(),value.end(),[](wchar_t c){return c<128||c==L'·';});
        int key=size*4+bold+latin*2;
        auto& font=fonts[key];
        if(!font) font=std::make_unique<gp::Font>(latin?L"Segoe UI":L"Malgun Gothic",float(size),bold?gp::FontStyleBold:gp::FontStyleRegular,gp::UnitPixel);
        gp::StringFormat fmt(wrap?0:gp::StringFormatFlagsNoWrap);
        fmt.SetAlignment(gp::StringAlignment(align));fmt.SetLineAlignment(wrap?gp::StringAlignmentNear:gp::StringAlignmentCenter);
        fmt.SetTrimming(gp::StringTrimmingEllipsisCharacter);
        gp::SolidBrush brush{gp::Color(color?color:ink)};
        g.DrawString(value.c_str(),int(value.size()),font.get(),gp::RectF(b.x,b.y,b.w,b.h),&fmt,&brush);
    }
    void brand(float x,float y) {
        int curves[][8]={{15,48,11,27,85,27,83,52},{17,76,19,61,58,56,76,81},{24,19,49,5,86,7,82,26},{82,26,77,46,19,69,15,48},{83,52,81,72,14,96,17,76}};
        auto state=g.Save();
        g.TranslateTransform(x,y);g.ScaleTransform(.25f,.25f);
        for(int i=0;i<5;i++){
            auto p=curves[i];
            gp::LinearGradientBrush brush(gp::Point(12,30),gp::Point(88,30),gp::Color(i<2?0xffb5300c:signal),gp::Color(i<2?signal:0xffff783d));
            gp::Pen pen(&brush,12.5f);pen.SetLineCap(gp::LineCapRound,gp::LineCapRound,gp::DashCapRound);
            g.DrawBezier(&pen,p[0],p[1],p[2],p[3],p[4],p[5],p[6],p[7]);
        }
        g.Restore(state);
        text(L"CoolTarae",{x+28,y-4,110,32},20,ink,true);
    }
    void glyph(S name,float x,float y,Color32 color) {
        auto l=[&](float a,float b,float c,float d){line(x+a,y+b,x+c,y+d,color,1.7f);};
        if(name==L"기록"){
            rect({x-7,y-7,14,14},7,0,color,1.55f);l(0,-4,0,0);l(0,0,-3,2);
        }else if(name==L"프로젝트"){
            rect({x-8,y-5,16,11},2,0,color,1.5f);l(-7,-6,-3,-6);l(-7,-2,7,-2);
        }else if(name==L"정리"){
            rect({x-8,y-7,11,11},2,0,color,1.5f);rect({x-3,y-3,11,11},2,panel,color,1.5f);
        }else if(name==L"search"){
            rect({x-8,y-8,12,12},6,0,color,2.2f);line(x+3,y+3,x+8,y+8,color,2.5f);
        }else if(name==L"settings"){
            for(int i=-1;i<=1;i++){float k=i*5.f,dx=i?3.f:-3.f;l(-7,k,7,k);rect({x+dx-2,y+k-2,4,4},2,paper,color,1.4f);}
        }else if(name==L"live"){
            for(int i=-2;i<=2;i++){float h=6.f-abs(i)*2;l(i*4.f,-h,i*4.f,h);}
        }else if(name==L"lock"){
            rect({x-3,y-7,6,10},3,0,color);rect({x-5,y-1,10,8},2,panel,color,1.6f);
        }else if(name==L"export"){
            l(0,2,0,-8);l(0,-8,-4,-4);l(0,-8,4,-4);l(-6,-1,-6,7);l(-6,7,6,7);l(6,7,6,-1);
        }else if(name==L"plus"){l(-6,0,6,0);l(0,-6,0,6);}
        else if(name==L"close"){l(-5,-5,5,5);l(-5,5,5,-5);}
        else if(name==L"down"){l(-4,-2,0,2);l(0,2,4,-2);}
        else if(name==L"left"){l(3,-5,-2,0);l(-2,0,3,5);}
        else if(name==L"right"){l(-3,-5,2,0);l(2,0,-3,5);}
        else if(name==L"more"){for(int i=-1;i<=1;i++)rect({x-1.4f+6*i,y-1.4f,2.8f,2.8f},1.4f,color);}
        else if(name==L"refresh"){
            gp::Pen p(gp::Color(color),1.7f);g.DrawArc(&p,x-6,y-6,12.f,12.f,-40.f,306.f);l(4,-8,5,-3);l(5,-3,0,-3);
        }
    }
    void appIcon(int agent,float x,float y){
        rect({x-13,y-13,26,26},6,agent==1?0xffda6942:0xfff6f6f8,0x24000000);
        if(agent==1) for(int i=0;i<12;i++){float a=i*.5236f;line(x,y,x+cosf(a)*9,y+sinf(a)*9,0xffffffff,1.7f);}
        else if(!agent) {
            auto state=g.Save();g.TranslateTransform(x,y);
            for(int i=0;i<6;i++){g.RotateTransform(60.f);rect({-4,-9,8,12},4,0,0xff313745,1.25f);}
            g.Restore(state);
        } else {
            line(x-8,y+6,x-3,y-3,0xff4184f3,3);line(x-3,y-3,x,y-8,0xff37b986,3);
            line(x,y-8,x+3,y-3,0xfff5af34,3);line(x+3,y-3,x+8,y+6,0xff5081ed,3);
        }
    }
    void fade(float y,float h) {
        gp::LinearGradientBrush brush(gp::PointF(0,y),gp::PointF(0,y+h),gp::Color(paper&0xffffff),gp::Color(paper));
        g.FillRectangle(&brush,0.f,y,W,h);
    }
    void shadow(Box b,float r) {
        if(transparent) for(int i=12;i>0;--i) rect(b.pad(-i*.9f),r+i*.9f,0x02000000);
    }
    // Same bevel, magnification and velocity term as Sources/Optics.c.
    // Copy only pixels in the moving lens; leave content outside this app alone.
    void lens(Box b,float radius,float velocity) {
        if(!transparent){rect(b,radius,soft,rim);return;}
        g.Flush(gp::FlushIntentionSync);GdiFlush();
        int sw=surface.width,sh=surface.height;
        int x0=int(b.x*scale),y0=int(b.y*scale),w=int(b.w*scale),h=int(b.h*scale);
        if(x0<0||y0<0||x0+w>sw||y0+h>sh||w<4||h<4) return;
        float rx=w*.5f,ry=h*.5f,r=min(radius*scale,min(rx,ry)),band=min(.76f*ry,.93f*r);
        auto src=surface.pixels;
        vector<uint32_t> tile(size_t(w)*h);
        for(int y=0;y<h;y++) for(int x=0;x<w;x++){
            float u=x+.5f-rx,v=y+.5f-ry,dx=max(0.f,fabsf(u)-rx+r),dy=max(0.f,fabsf(v)-ry+r);
            float dist=sqrtf(dx*dx+dy*dy);
            if(dist>r) continue;
            float t=clamp(1-(r-dist)/band,0.f,1.f),offset=.39f*band*t*t/max(1.f,dist);
            float sx=clamp(x0+rx-.5f+u*.853f-copysignf(dx*offset,u)-velocity*ry*.082f*(1-t),0.f,sw-1.01f);
            float sy=clamp(y0+ry-.5f+v*.853f-copysignf(dy*offset,v),0.f,sh-1.01f);
            int ix=int(sx),iy=int(sy);
            auto p=src+iy*sw+ix;float a=sx-ix,c=sy-iy;
            uint32_t col=0xff000000;
            for(int k:{0,8,16}){
                auto channel=[&](int n){return float((p[n]>>k)&255);};
                float color=(channel(0)*(1-a)+channel(1)*a)*(1-c)+(channel(sw)*(1-a)+channel(sw+1)*a)*c;
                col|=uint32_t(color+.5f)<<k;
            }
            tile[y*w+x]=col;
        }
        for(int y=0;y<h;y++) for(int x=0;x<w;x++) if(auto color=tile[y*w+x]) src[(y0+y)*sw+x0+x]=color;
        rect(b,radius,dark?0x50724432:0x41ffbc9d,dark?0x8cf3c2ac:0xaaffab8b,1.35f);
        line(b.x+radius,b.y+1,b.x+b.w-radius,b.y+1,0xc0ffffff,1.25f);
    }
};
