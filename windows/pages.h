#pragma once
#include "app.h"

void App::button(Canvas& c,Box b,S label,Action action,bool pill,bool primary) {
    bool hot=sheet==None||sheet==Find?hover==int(hits.size()):b.has(mouseX,mouseY);
    bool glyph=label.starts_with(L"@");
    if(primary||pill||hot)c.rect(b,b.h*.5f,primary?c.soft:hot?c.hover:c.panel,primary?c.rim:pill?c.rule:0);
    if(glyph)c.glyph(label.substr(1),b.cx(),b.cy(),primary?c.accent:c.ink);
    else c.text(label,b,13,primary?c.accent:c.ink,true,1);
    hit(b,move(action));
}
void App::tabs(Canvas& c,int id,Box b,const vector<S>& names,int active,function<void(int)> select) {
    int n=int(names.size()); float w=b.w/n;
    bool dock=id==1,drag=grab==id;
    rails[id]={b,n,select};
    Box lens{clamp(mouseX,b.x+w*.42f,b.x+b.w-w*.42f)-w*.53f,b.y-4,w*1.06f,b.h+8};
    if(dock){
        auto trayBox=b.pad(-5);
        c.shadow(trayBox,29);
        if(drag&&glass)c.lens(lens,lens.h*.5f,velocity);
        c.rect(trayBox,29,glass?(dark?(drag?0xb32a2a2c:0xe62a2a2c):(drag?0xbfffffff:0xe8ffffff)):c.panel,c.rule);
        if(drag){
            c.rect(lens,lens.h/2,glass?(dark?0x734f2d21:0x73ffddd2):c.soft,c.rim,1.25f);
            c.line(lens.x+23,lens.y+1,lens.x+lens.w-23,lens.y+1,0xbbffffff);
        }
    }
    for(int i=0;i<n;i++){
        Box k{b.x+i*w,b.y,w,b.h};
        if(!drag&&i==active)c.rect(k.pad(1),b.h/2,c.soft,c.rim);
        else if(!drag&&hover==int(hits.size()))c.rect(k.pad(1),b.h/2,c.hover);
        Color32 color=(drag?rails[id].at(mouseX):active)==i?c.accent:c.ink;
        if(dock){
            c.glyph(names[i],k.cx()-(i==1?32:21),k.cy(),color);
            k.x+=12;
        }
        c.text(names[i],k,13,color,true,1);
        hit({b.x+i*w,b.y,w,b.h},[select,i]{select(i);},id,i);
    }
    if(drag&&!dock)c.lens(lens,lens.h*.5f,velocity);
}
S elapsed(Time t) {
    Time diff=max(Time(0),now()-t);
    wchar_t buf[64];swprintf_s(buf,L"%02lld:%02lld",diff/60,diff%60);
    return buf;
}
void App::row(Canvas& c,Box b,int index,Time time,bool day) {
    auto& a=feed.items[index];
    if(hover==int(hits.size())&&sheet==None)c.rect(b,12,c.hover);
    auto x=b.x,y=b.y,w=b.w;
    c.text(stamp(time,day?L"%H:%M":L"%m.%d"),{x+7,y,62,62},13,c.quiet);
    c.appIcon(a.agent,x+91,y+31);
    c.text(a.title,{x+119,y+6,w-260,26},15,c.ink,true);
    auto name=a.cwd.filename().wstring();
    c.text(agents[a.agent]+(name.empty()?S{}:L"  ·  "+name),{x+119,y+31,w-250,22},13,c.quiet);
    if(a.state==Active)c.glyph(L"live",x+w-125,y+31,c.signal);
    if(a.live()||a.state==Failed)c.text(a.state==Active?elapsed(a.start?a.start:a.when):states[a.state],{x+w-112,y,77,62},13,c.accent,true,2);
    c.glyph(L"right",x+w-18,y+31,c.quiet);
    hit(b,[this,index,day]{if(index<int(feed.items.size()))details(feed.items[index],day?date:0);});
}
void App::entries(Canvas& c,Box area,vector<std::pair<Time,int>> list,bool day) {
    std::sort(list.rbegin(),list.rend());
    if(list.empty())c.text(loading?L"기록을 읽고 있습니다":day?L"이날의 대화가 없습니다":L"관련 대화가 없습니다",area,15,c.quiet,false,1);
    auto saved=c.g.Save();c.g.SetClip(gp::RectF(area.x,area.y,area.w,area.h));
    limit=max(0,int(list.size()*66-area.h+(sheet==Find?16:99)));
    int position=sheet==None||sheet==Find?scroll:behind;
    for(int i=position/66;i<int(list.size());i++) {
        float y=area.y+i*66-position;if(y>=area.y+area.h)break;
        auto [when,index]=list[i];row(c,{area.x,y,area.w,62},index,when,day);
        auto& b=hits.back().area;
        b.h=max(0.f,min(area.y+area.h,b.y+b.h)-max(b.y,area.y));b.y=max(b.y,area.y);
    }
    c.g.Restore(saved);
}
void App::journal(Canvas& c) {
    static const S days[]={L"일",L"월",L"화",L"수",L"목",L"금",L"토"};
    float col=B/7;
    Box strip{L,122,B,98};
    auto chooseDay=[this](int i){jump(mid(endDay,i-6));};
    rails[2]={strip,7,chooseDay};
    auto day=grab==2?mid(endDay,rails[2].at(mouseX)-6):date;
    auto d=local(day);
    S label=to_wstring(d.tm_mon+1)+L"월 "+to_wstring(d.tm_mday)+L"일";
    c.text(label,{L-3,58,178,53},30,c.ink,true);
    float dx=15.f*(d.tm_mon>=9)+15.f*(d.tm_mday>=10);
    c.text(days[d.tm_wday]+L"요일",{L+122+dx,73,72,31},15,c.quiet,true);
    c.glyph(L"down",L+181+dx,91,c.quiet);
    hit({L,58,232,55},[this]{month=date;openSheet(Calendar);});
    button(c,{R-104,68,30,34},L"@left",[this]{shift(-1);});
    button(c,{R-74,68,44,34},L"오늘",[this]{jump(now());});
    button(c,{R-30,68,30,34},L"@right",[this]{shift(1);});
    for(int i=0;i<7;i++) {
        auto t=mid(endDay,i-6);auto dt=local(t);
        Box cell{L+col*i,122,col,98};
        if(grab!=2&&t==day)c.rect(cell.pad(2),21,c.soft,c.rim);
        else if(grab!=2&&hover==int(hits.size()))c.rect(cell.pad(2),21,c.hover);
        c.text(days[dt.tm_wday]+L"  "+to_wstring(dt.tm_mday),{cell.x,131,col,30},15,t==day?c.accent:c.ink,true,1);
        auto found=feed.days.find(t);
        float step=(col-20)/24;
        for(int j=0;j<24;j++) {
            int count=found==feed.days.end()?0:found->second.bin[j];
            float h=count?min(30.f,7+6*log2f(count+1.f)):(j%6?4.f:8.f);
            auto colr=t==day?(count?c.signal:c.rim):(count?c.sub:dark?0xff535355:0xffcccbca);
            c.rect({cell.x+9+(j+.5f)*step-1,184-h/2,min(2.6f,step*.67f),h},1.3f,colr);
        }
        hit(cell,[chooseDay,i]{chooseDay(i);},2,i);
    }
    if(grab==2)c.lens({clamp(mouseX,L+col*.48f,R-col*.48f)-col*.51f,119,col*1.02f,104},22,velocity);
    vector<std::pair<Time,int>> list;
    if(feed.days.count(day)) for(auto [i,t]:feed.days.at(day).last) if(!filter||feed.items[i].agent==filter-1)list.emplace_back(t,i);
    c.text(L"대화  "+to_wstring(list.size()),{L,239,160,35},14,c.ink,true);
    button(c,{R-124,239,124,34},filter?agents[filter-1]+L"  ∨":L"모든 앱  ∨",[this]{
        int n=popup(win,{L"모든 앱",L"Codex",L"Claude",L"Antigravity"},filter);
        if(n>=0){filter=n;scroll=0;redraw();}
    });
    c.line(L,277,R,277,c.rule,1);
    entries(c,{L,281,B,H-281},move(list),true);
}
void App::shelf(Canvas& c) {
    if(project.empty()) {
        c.text(L"대화와 연결할 프로젝트 폴더를 선택하세요.",{L,H/2-65,B,40},16,c.sub,false,1);
        button(c,{W/2-72,H/2,144,40},L"폴더 추가",[this]{addProject();},true,true);
        return;
    }
    c.text(project.filename().wstring()+L"  ˅",{L,57,B-201,48},27,c.ink,true);
    hit({L,57,B-201,48},[this]{
        vector<S> names;for(auto& p:folders)names.push_back(p.filename().wstring());
        int n=popup(win,names);if(n>=0&&n<int(folders.size()))choose(folders[n]);
    });
    c.text(displayPath(project)+L"  ↗",{L,101,B-130,25},13,c.quiet);
    hit({L,101,B-130,25},[this]{openFolder(project);});
    button(c,{R-148,67,35,35},L"@프로젝트",[this]{openFolder(project);});
    button(c,{R-110,67,35,35},L"@export",[this]{exportNote();});
    button(c,{R-72,67,35,35},L"@plus",[this]{addProject();});
    button(c,{R-34,67,35,35},L"@more",[this]{settingsMore();});
    int n=int(folders.size()),index=int(std::find(folders.begin(),folders.end(),project)-folders.begin());
    int count=min(n,min(7,int(B/99))),start=clamp(index-count/2,0,n-count);
    float pitch=min(116.f,B/max(1,count));
    for(int i=0;i<count;i++) {
        Path folder=folders[start+i];float x=W/2+(i-(count-1)*.5f)*pitch;bool chosen=folder==project;
        auto color=chosen?0xff397fff:c.folder;
        c.rect({x-14,158,14,9},3,color);c.rect({x-14,161,28,20},3,color);c.line(x-12,164,x+11,164,0xccffffff,2);
        c.text(folder.filename().wstring(),{x-pitch*.49f,187,pitch*.98f,28},13,chosen?c.ink:c.quiet,chosen,1);
        if(chosen)c.line(x-8,216,x+8,216,c.signal,2.5f);
        hit({x-pitch/2,145,pitch,80},[this,folder]{choose(folder);});
    }
    tabs(c,3,{L,235,346,34},{L"대화",L"Git 변경",L"빌드",L"스냅샷"},section,[this](int i){section=i;scroll=0;inspect();});
    c.line(L,277,R,277,c.rule,1);
    if(section==0){
        vector<std::pair<Time,int>> list;
        for(int i=0;i<int(feed.items.size());i++)if(feed.items[i].matches(project))list.emplace_back(feed.items[i].when,i);
        entries(c,{L,291,B,H-291},move(list),false);return;
    }
    auto saved=c.g.Save();
    c.g.SetClip(gp::RectF(L,281,B,H-355));
    int pos=sheet==None?scroll:behind;
    float y=294.f-pos;
    size_t baseHits=hits.size();
    auto line=[&](S text,bool title=false) {
        float h=title?38.f:26.f;
        if(y+h>281&&y<H-74)c.text(text,{L+6,y,B-12,h},title?16:14,title?c.ink:c.sub,title);
        y+=h;
    };
    if(section==1) {
        if(!git.valid)line(worker.pending?L"Git 기록을 읽고 있습니다":L"Git 설치 여부와 저장소 경로를 확인하세요.");
        else {
            line(L"변경 파일  "+to_wstring(git.changes.size())+L"개",true);
            for(auto& v:git.changes)line(v);
            y+=20;line(L"최근 커밋",true);for(auto& v:git.commits)line(v);
        }
    } else if(section==2) {
        int count=0;
        for(auto& f:lib.files) if(under(f.file,project)){
            count++;
            if(y>224&&y<H-74) {
                c.text(f.file.filename().wstring(),{L,y,B-150,26},15,c.ink,true);
                c.text(displayPath(f.file),{L,y+24,B-20,24},13,c.quiet);
                c.text(bytes(f.size),{R-125,y,120,27},13,c.sub,false,2);
                hit({L,y,B,53},[this,f]{if(f.apk())inspectApk(f.file);else openFolder(f.file,true);});
            }
            y+=61;
        }
        if(!count)line(scanning?L"빌드를 찾고 있습니다":L"이 폴더에 APK나 AAB 파일이 없습니다.");
    } else {
        bool on=autos.count(project.native())!=0;
        button(c,{L,y,155,36},on?L"자동 저장 켜짐":L"5분마다 자동 저장",[this,on]{
            if(on)autos.erase(project.native());else autos.insert(project.native());
            prefs->put(project.native(),on?L"":L"1",L"auto");lastAuto=GetTickCount64();
        },true,on);
        button(c,{R-125,y,125,36},L"지금 저장",[this]{
            if(busy)return;busy=true;
            task([this,p=project]{
                bool changed=saveSnapshot(p);
                return [this,changed]{busy=false;tell(changed?L"스냅샷을 저장했습니다":L"저장할 변경이 없습니다");inspect();};
            },L"저장할 소스가 없거나 크기 한도를 넘었습니다.");
        },true,true);
        y+=48;line(L"2 MB 미만의 소스 파일만 저장합니다. 복원할 때는 새 폴더를 만듭니다.");
        y+=12;line(L"저장본  "+to_wstring(snapshots.size())+L"개",true);
        for(auto& v:snapshots){
            c.text(stamp(modified(v),L"%Y. %m. %d    %H:%M:%S"),{L+6,y,280,38},15,c.ink);
            button(c,{R-163,y,163,35},L"새 폴더에 복원",[this,v]{
                Path dest=pickFolder(win,L"복원할 상위 폴더 선택");if(dest.empty())return;
                task([this,v,dest]{auto result=restore(v,dest);return [this,result]{openFolder(result);tell(L"새 폴더에 복원했습니다");};});
            },true);
            y+=48;
        }
    }
    for(size_t i=baseHits;i<hits.size();i++)if(hits[i].area.y<281||hits[i].area.cy()>H-74)hits[i].area={};
    c.g.Restore(saved);
    limit=max(0,int(y+pos-H+99));
}
void App::dragStorage(int i) {
    if(storageTab||visible.empty())return;
    marked.clear();
    for(int j=min(i,dragStart);j<=max(i,dragStart)&&j<int(visible.size());j++)
        if(visible[j]<int(lib.pairs.size()))marked.insert(lib.pairs[visible[j]].copy.file.native());
    redraw();
}
void App::storage(Canvas& c) {
    visible.clear();
    uint64_t size=0;
    auto at=[&](int i)->const Artifact&{return storageTab?lib.files[i]:lib.pairs[i].copy;};
    for(int i=0;i<int(storageTab?lib.files.size():lib.pairs.size());i++){
        const auto& f=at(i);
        if(storageTab==2&&!pins.count(f.file.native()))continue;
        visible.push_back(i);size+=f.size;
    }
    const vector<S> titles={L"중복 사본",L"전체 파일",L"보호한 파일"};
    c.text(titles[storageTab],{L,58,170,49},25,c.ink,true);
    c.text(scanning?L"확인 중":bytes(size),{L+(storageTab==2?159.f:124.f),59,215,49},23,c.quiet,true);
    c.text(L"여유 공간  "+bytes(lib.freeSpace),{R-220,71,177,33},13,c.sub,false,2);
    button(c,{R-35,70,34,34},L"@refresh",[this]{scan();});
    int n=int(visible.size());float pitch=B/max(1,n);
    if(n){
        int stride=max(1,int(ceilf(3/pitch)));
        for(int i=0;i<n;i+=stride){
            auto& f=at(visible[i]);float h=10+45*sqrtf(float(double(f.size)*n/max(double(size),1.0))/3);
            h=min(h,58.f);
            c.rect({L+i*pitch+1,170-h,min(52.f,max(2.f,stride*pitch-4)),h},3,marked.count(f.file.native())?c.signal:dark?0xff67676a:0xffc5c4c4);
        }
        if(!storageTab){
            Box b{L,109,B,64};rails[4]={b,n,[this](int i){dragStorage(i);}};hit(b,[]{},4);
        }
    }
    c.text(!storageTab?L"막대를 드래그하면 사본이 선택됩니다. 보존본은 유지됩니다.":L"파일을 누르면 상위 폴더가 열립니다.",{L,173,B,23},12,c.quiet);
    tabs(c,5,{L,203,304,34},titles,storageTab,[this](int i){storageTab=i;scroll=0;marked.clear();});
    c.text(to_wstring(n)+L"개",{R-102,204,102,34},14,c.quiet,false,2);c.line(L,245,R,245,c.rule,1);
    float bottom=storageTab?H-79:H-138;
    auto saved=c.g.Save();c.g.SetClip(gp::RectF(L,247,B,bottom-247));
    int pos=sheet==None?scroll:behind;
    if(!n)c.text(scanning?L"파일을 찾고 있습니다":titles[storageTab]+L" 항목이 없습니다",{L,257,B,bottom-257},15,c.quiet,false,1);
    for(int j=pos/77;j<n;++j) {
        int i=visible[j];auto& f=at(i);float y=258.f+j*77-pos;
        if(y>=bottom)break;
        S path=f.file.native();bool checked=marked.count(path)!=0,locked=pins.count(path)!=0;
        if(!storageTab){
            c.rect({L+14,y+20,17,17},9,checked?c.signal:0,checked?c.signal:c.sub,1.4f);
            if(checked){c.line(L+18,y+28,L+21,y+32,0xffffffff);c.line(L+21,y+32,L+28,y+25,0xffffffff);}
        }
        float x=L+(storageTab?5.f:47.f);
        c.text(f.file.filename().wstring(),{x,y,B-242,23},14,c.ink,true);
        c.text((storageTab?L"":L"사본   ")+displayPath(f.file),{x,y+22,B-220,19},12,c.sub);
        if(!storageTab)c.text(L"보존   "+displayPath(lib.pairs[i].keep.file),{x,y+41,B-220,19},12,c.quiet);
        c.text(bytes(f.size),{R-166,y+10,94,32},13,c.sub,false,2);
        if(y+25>247&&y+25<bottom){
            hit({L,max(247.f,y),B-165,min(bottom,y+64)-max(247.f,y)},[this,path]{
                if(storageTab)openFolder(path,true);
                else if(marked.count(path))marked.erase(path);else marked.insert(path);
            });
            if(storageTab&&f.apk())button(c,{R-65,y+10,35,31},L"버전",[this,path]{inspectApk(path);});
            button(c,{R-31,y+10,31,31},L"@lock",[this,path,locked]{
                if(locked)pins.erase(path);else pins.insert(path);
                prefs->put(path,locked?L"":L"1",L"pin");scan();
            },false,locked);
        }
    }
    c.g.Restore(saved);limit=max(0,int(77*n-bottom+267));
    if(!storageTab&&n){
        bool all=marked.size()==visible.size();
        button(c,{L,bottom+7,97,36},all?L"선택 해제":L"전체 선택",[this,all]{marked.clear();if(!all)for(auto& p:lib.pairs)marked.insert(p.copy.file.native());});
        if(marked.empty()||busy||scanning)c.text(L"휴지통으로 이동",{R-190,bottom+7,187,36},13,c.quiet,false,2);
        else button(c,{R-190,bottom+7,190,36},to_wstring(marked.size())+L"개 휴지통으로 이동",[this]{recycle();},true,true);
    }
}

void App::overlay(Canvas& c) {
    hits.clear();rails.clear();
    if(sheet==Find){
        c.rect({0,0,W,H},0,c.paper);
        c.brand(W/2-59,16);
        button(c,{R-60,17,60,32},L"닫기",[this]{closeSheet();});
        c.rect({L,69,B,52},17,c.panel,c.rule);c.glyph(L"search",L+24,95,c.quiet);
        vector<std::pair<Time,int>> list;
        auto q=lower(trim(query));
        for(int i=0;i<int(feed.items.size());i++){
            auto& a=feed.items[i];
            if(lower(a.title+L" "+agents[a.agent]+L" "+a.cwd.native()).find(q)!=S::npos)list.emplace_back(a.when,i);
        }
        c.text(L"대화   "+to_wstring(list.size()),{L,130,170,34},14,c.sub,true);
        entries(c,{L,171,B,H-185},move(list),false);
        return;
    }
    c.rect({0,0,W,H},0,0x55000000);
    float w=(sheet==Details?min(W-56,730.f):min(526.f,W-62));
    float h=sheet==Details?H-68:sheet==Rename?193.f:sheet==Calendar?390.f:min(480.f,H-54);
    Box frame{(W-w)/2,(H-h)/2,w,h};
    c.shadow(frame,23);c.rect(frame,23,c.paper,c.rule);
    float x=frame.x+27,y=frame.y+22,r=frame.x+w-27,b=frame.y+h-23;
    hit({0,0,W,H},[this]{closeSheet();});hit(frame,[]{});
    button(c,{r-31,y,31,31},L"@close",[this]{closeSheet();});
    limit=0;
    if(sheet==Rename){
        c.text(L"표시 제목 수정",{x,y,320,35},18,c.ink,true);
        c.rect({x,y+48,r-x,40},10,c.panel,c.rule);
        button(c,{r-83,b-34,83,34},L"저장",[this]{key(VK_RETURN,false);},true,true);
    }else if(sheet==Details){
        c.appIcon(selected.agent,x+14,y+16);
        c.text(selected.title,{x+39,y-2,r-x-129,36},18,c.ink,true);
        button(c,{r-88,y,52,32},L"수정",[this]{openSheet(Rename);},true);
        c.text(agents[selected.agent]+L"   ·   "+states[selected.state]+L"   ·   "+stamp(selected.when),{x,y+39,w-54,25},13,c.sub);
        c.line(x,y+75,r,y+75,c.rule,1);
        auto saved=c.g.Save();c.g.SetClip(gp::RectF(x,y+78,w-54,h-171));
        float top=y+88-scroll;
        if(!trail.files.empty()){
            c.text(L"변경 파일  "+to_wstring(trail.files.size())+L"개",{x,top,w-54,30},14,c.ink,true);top+=34;
            for(auto& f:trail.files){c.text(f,{x,top,w-60,23},13,c.sub);top+=25;}
            top+=18;
        }
        if(trail.notes.empty())c.text(selected.agent==2?L"Antigravity는 제목과 상태를 표시합니다.":L"표시할 메시지가 없습니다.",{x,top,r-x,44},14,c.quiet);
        for(auto& note:trail.notes) {
            c.text(note.role+L"     "+stamp(note.when),{x,top,w-54,26},14,c.ink,true);top+=32;
            gp::Font font(L"Malgun Gothic",15.f,gp::FontStyleRegular,gp::UnitPixel);
            gp::RectF bounds;
            c.g.MeasureString(note.text.c_str(),int(note.text.size()),&font,gp::RectF(0,0,w-68,6000),&bounds);
            float lines=max(25.f,ceilf(bounds.Height)+4);
            c.text(note.text,{x,top,w-60,lines},15,c.ink,false,0,true);top+=lines+17;
        }
        limit=max(0,int(top+scroll-b+51));
        c.g.Restore(saved);
        c.line(x,b-51,r,b-51,c.rule,1);
        if(!selected.cwd.empty())button(c,{x,b-38,min(w-356,265.f),38},L"폴더  ·  "+selected.cwd.filename().wstring(),[this]{openFolder(selected.cwd);},true);
        button(c,{r-256,b-38,90,38},L"내용 복사",[this]{
            S s=selected.title+L"\r\n"; for(auto& n:trail.notes)s+=n.role+L"  "+n.text+L"\r\n";
            for(auto& p:trail.files)s+=p+L"\r\n";copyText(win,s);tell(L"복사했습니다");
        },true);
        button(c,{r-157,b-38,157,38},agents[selected.agent]+L" 열기",[this]{openAgent(selected.agent);},true,true);
    }else if(sheet==Calendar) {
        auto d=local(month);d.tm_mday=1;d.tm_isdst=-1;auto first=mktime(&d);
        c.text(to_wstring(d.tm_year+1900)+L"년  "+to_wstring(d.tm_mon+1)+L"월",{x,y,215,33},19,c.ink,true);
        for(int i:{-1,1})button(c,{r-106+float(i*20),y,35,33},i<0?L"@left":L"@right",[this,d,i]()mutable{d.tm_mon+=i;month=mktime(&d);});
        for(int i=0;i<7;i++)c.text(S(1,L"일월화수목금토"[i]),{x+67*i,y+46,60,26},13,c.quiet,false,1);
        for(int i=0;i<42;i++){
            auto t=mid(first,i-d.tm_wday);
            if(local(t).tm_mon!=d.tm_mon||t>mid(now()))continue;
            Box a{x+67*(i%7),y+79+43*(i/7),60,36};
            button(c,a,to_wstring(local(t).tm_mday),[this,t]{closeSheet();jump(t);},false,t==date);
            if(feed.days.count(t)) c.rect({a.cx()-2,a.y+31,4,4},2,c.signal);
        }
    }else if(sheet==Preferences) {
        c.brand(x,y+4);
        tabs(c,6,{x,y+52,r-x,35},{L"기본 설정",L"데이터"},settingsPage,[this](int n){settingsPage=n;});
        if(!settingsPage) {
            c.text(L"화면 모드",{x,y+111,116,37},15,c.ink,true);
            tabs(c,7,{r-260,y+111,260,35},{L"시스템",L"라이트",L"다크"},appearance,[this](int i){appearance=i;prefs->put(L"theme",to_wstring(i));theme();});
            c.text(L"트레이에 작업 수와 상태 표시",{x,y+166,321,38},14,c.ink,true);
            button(c,{r-80,y+167,80,35},trayDetails?L"켬":L"끔",[this]{trayDetails=!trayDetails;prefs->put(L"details",trayDetails?L"1":L"0");updateTray();},true,trayDetails);
            c.line(x,y+222,r,y+222,c.rule,1);
            float top=y+239;
            for(auto& pair:vector<std::pair<S,S>>{{L"기록 · 프로젝트 · 정리",L"Ctrl + 1, 2, 3"},{L"날짜 또는 프로젝트 이동",L"←   →"},{L"오늘로 이동",L"Ctrl + T"},{L"검색 · 폴더 추가",L"Ctrl + F, O"},{L"새로고침 · 종료",L"Ctrl + R, Q"}}) {
                c.text(pair.first,{x,top,230,32},14,c.sub);
                c.text(pair.second,{r-150,top,150,32},14,c.ink,true,2);top+=35;
            }
        }else{
            c.text(L"작업 기록",{x,y+107,200,30},16,c.ink,true);
            c.text(L"약 5초마다 로컬 기록의 변경을 확인합니다. 창을 닫으면 트레이에 필요한 상태만 갱신합니다. 일부 작업 상태는 마지막 활동 시각을 기준으로 추정합니다.",{x,y+147,r-x,88},14,c.sub,false,0,true);
            c.text(L"파일과 스냅샷",{x,y+230,245,33},16,c.ink,true);
            c.text(L"등록한 폴더와 문서의 Codex, 사용자 폴더의 android에서 APK와 AAB를 찾습니다. 스냅샷에는 코드에 직접 적은 비밀값이 포함될 수 있습니다. 자동 저장은 25개에서 멈춥니다.",{x,y+269,r-x,105},14,c.sub,false,0,true);
            button(c,{x,b-39,206,38},L"기본 프로젝트 다시 표시",[this]{for(auto& p:prefs->keys(L"hide"))prefs->put(p,L"",L"hide");loadProjects();tell(L"기본 폴더를 다시 찾습니다");},true);
        }
    }else if(sheet==Status){
        c.text(L"작업 상태",{x,y,195,32},19,c.ink,true);
        MEMORYSTATUSEX mem{sizeof(mem)};GlobalMemoryStatusEx(&mem);
        c.text((cpuPercent<0?S{}:L"CPU  "+to_wstring(cpuPercent)+L"%    ·    ")+L"메모리  "+to_wstring(mem.dwMemoryLoad)+L"%    ·    CoolTarae  "+bytes(Memory().working),{x,y+46,r-x,27},14,c.sub);
        if(feed.reset>now())c.text(L"Codex 사용량  "+to_wstring(feed.usage)+L"%    ·    "+stamp(feed.reset)+L" 초기화",{x,y+77,r-x,28},14,c.sub);
        vector<std::pair<Time,int>> list;
        for(int i=0;i<int(feed.items.size());i++)if(feed.items[i].live())list.emplace_back(feed.items[i].when,i);
        auto saved=c.g.Save();c.g.SetClip(gp::RectF(x,y+117,r-x,b-y-117));
        int j=0;
        for(auto& a:list) {
            float top=y+121+60*j++-scroll;
            if(top<y+106||top>b-31)continue;
            int i=a.second;auto& item=feed.items[i];
            c.appIcon(item.agent,x+16,top+23);c.text(item.title,{x+45,top,r-x-155,46},14,c.ink,true);
            c.text(states[item.state],{r-94,top,90,46},13,c.accent,true,2);
            hit({x,top,r-x,48},[this,i]{if(i<int(feed.items.size()))details(feed.items[i],0);});
        }
        if(!j)c.text(L"진행 중인 작업이 없습니다",{x,y+151,r-x,89},15,c.quiet,false,1);
        limit=max(0,int(y+121+60*j-b));c.g.Restore(saved);
    }
}
void App::draw(Canvas& c) {
    W=c.W;H=c.H;B=min(1000.f,W-(W<790?58.f:92.f));L=(W-B)*.5f;R=L+B;
    hits.clear();rails.clear();limit=0;
    c.brand(W/2-59,16);hit({W/2-73,9,146,37},[this]{openSheet(Status);});
    int live=feed.count(Active)+feed.count(Ask);
    if(live){
        c.glyph(L"live",W-144,29,c.signal);
        c.text(to_wstring(live)+L"개 진행 중",{W-127,12,83,34},12,c.ink,true);
        hit({W-160,10,106,39},[this]{openSheet(Status);});
    }
    button(c,{W-53,11,35,35},L"@settings",[this]{openSheet(Preferences);});
    if(page==0)journal(c);else if(page==1)shelf(c);else storage(c);
    if(page==0||(page==1&&section==0))c.fade(H-97,97);
    if(limit>0&&sheet==None){
        float high=H-400,thumb=max(26.f,high*high/(high+limit));
        c.rect({W-11,283+(high-thumb)*scroll/limit,5,thumb},3,dark?0xff626263:0xffc5c3c2);
    }
    Box rail{W/2-188,H-70,312,42};
    tabs(c,1,rail,{L"기록",L"프로젝트",L"정리"},page,[this](int n){go(n);});
    Box search{W/2+141,H-75,52,52};
    c.shadow(search,26);c.rect(search,26,c.panel,c.rule);
    button(c,search,L"@search",[this]{openSheet(Find);});
    if(sheet!=None)overlay(c);
    if(!notice.empty()){
        Box n{W/2-250,H-128,500,39};
        c.rect(n,19,c.panel,c.rule);c.text(notice,n,13,c.ink,true,1);
    }
    if(focus>=0&&focus<int(hits.size()))c.rect(hits[focus].area.pad(1),9,0,c.accent,1.6f);
}
void App::render() {
    if(!win||!dirty)return;
    RECT rc{};GetClientRect(win,&rc);
    if(!buffer.ensure(rc.right,rc.bottom))return;
    Canvas c(buffer,dark,dpi,glass);
    draw(c);
    if(scroll>limit){scroll=limit;c.g.Clear(gp::Color(c.paper));draw(c);}
    dirty=false;
}
