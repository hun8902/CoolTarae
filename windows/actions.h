#pragma once
#include "pages.h"
void App::closeSheet() {
    if(edit){DestroyWindow(edit);edit=nullptr;}
    if(editFont){DeleteObject(editFont);editFont=nullptr;}
    if(sheet!=None)scroll=behind;
    sheet=None;trail={};selected={};++detailId;
    focus=hover=-1;
    if(win)SetFocus(win);
    redraw();
}
void App::input(S initial) {
    query=initial;
    float x=sheet==Find?L+47:W/2-228,y=sheet==Find?81:H/2-18,w=sheet==Find?B-65:456;
    edit=CreateWindowExW(0,L"EDIT",initial.c_str(),WS_CHILD|WS_VISIBLE|WS_TABSTOP|ES_AUTOHSCROLL,
        int(x*dpi),int(y*dpi),int(w*dpi),int(27*dpi),win,nullptr,GetModuleHandleW(nullptr),nullptr);
    editFont=CreateFontW(-int(17*dpi),0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Malgun Gothic");
    SendMessageW(edit,WM_SETFONT,WPARAM(editFont),TRUE);SendMessageW(edit,EM_SETLIMITTEXT,180,0);
    SendMessageW(edit,EM_SETSEL,0,-1);SetFocus(edit);
}
void App::openSheet(Sheet which) {
    if(sheet==None)behind=scroll;
    if(edit)closeSheet();
    sheet=which;scroll=0;hover=focus=-1;
    if(which==Find){query.clear();input(L"");}
    if(which==Rename)input(selected.title);
    redraw();
}
void App::details(Session a,Time day){
    openSheet(Details);selected=a;selectedDay=day;trail={};
    int id=++detailId;
    task([this,id,a,day]{
        Trail t;t.read(a,day);
        return [this,id,t=move(t)]()mutable{if(detailId==id)trail=move(t);};
    });
}
void App::openAgent(int agent) {
    S names[]={L"Codex.exe",L"Claude.exe",L"Antigravity.exe"};
    if(agent==0) {
        DWORD n=0;
        if(RegGetValueW(HKEY_CLASSES_ROOT,L"codex",L"URL Protocol",RRF_RT_REG_SZ,nullptr,nullptr,&n)==ERROR_SUCCESS) {
            if(INT_PTR(ShellExecuteW(win,L"open",L"codex://",nullptr,nullptr,SW_SHOWNORMAL))>32)return;
        }
    }
    for(auto p:{loc.home/L"AppData/Local/Programs"/agents[agent]/names[agent],
                loc.home/L"AppData/Local"/agents[agent]/names[agent],Path(env(L"ProgramFiles"))/agents[agent]/names[agent]})
        if(normal(p)&&INT_PTR(ShellExecuteW(win,L"open",p.c_str(),nullptr,nullptr,SW_SHOWNORMAL))>32)return;
    for(auto root:{FOLDERID_Programs,FOLDERID_CommonPrograms}){
        auto base=known(root,{});
        for(auto path:{base/(agents[agent]+L".lnk"),base/agents[agent]/(agents[agent]+L".lnk")})
            if(normal(path)&&INT_PTR(ShellExecuteW(win,L"open",path.c_str(),nullptr,nullptr,SW_SHOWNORMAL))>32)return;
    }
    tell(agents[agent]+L" 앱을 찾지 못했습니다. 설치 경로를 확인하세요.");
}
void App::addProject() {
    auto p=pickFolder(win,L"프로젝트 폴더 추가");
    if(p.empty())return;
    if(!normal(p,true)||p==p.root_path()){tell(L"일반 프로젝트 폴더를 선택하세요");return;}
    prefs->put(p.native(),L"1",L"folder");prefs->put(p.native(),L"",L"hide");
    go(1);loadProjects(p);
}
void App::settingsMore() {
    auto p=project;
    int n=popup(win,{L"프로젝트 경로 복사",L"인계 문서 저장",L"목록에서 숨기기"});
    if(n==0){copyText(win,p.native());tell(L"경로를 복사했습니다");}
    if(n==1)exportNote();
    if(n==2){
        prefs->put(p.native(),L"1",L"hide");
        prefs->put(p.native(),L"",L"auto");autos.erase(p.native());
        loadProjects();
    }
}
void App::exportNote() {
    if(busy||project.empty())return;
    Path dest=pickFolder(win,L"인계 문서를 저장할 폴더 선택");
    if(dest.empty())return;
    busy=true;
    auto file=dest/(L"CoolTarae-"+stamp(now(),L"%Y%m%d-%H%M%S")+L".md");
    task([this,p=project,file,items=feed.items]{
        Library l;l.scan({p},{},{},false);
        History h;h.read(p);Feed f;f.items=items;
        createFile(file,utf8(handoff(p,h,f,l)));
        return [this,file]{busy=false;tell(file.filename().wstring()+L" 저장 완료");};
    });
}
void App::inspectApk(Path file){
    tell(L"APK와 기기 버전을 확인합니다");
    task([this,file]{
        S version=apkVersion(file);
        return [this,file,version]{MessageBoxW(win,version.c_str(),file.filename().c_str(),MB_OK|MB_ICONINFORMATION);};
    });
}
void App::recycle() {
    if(scanning||busy||marked.empty()||review)return;
    vector<Pair> pairs;
    S list;
    for(auto& p:lib.pairs)if(marked.count(p.copy.file.native())){
        if(pairs.size()<3)list+=L"\n\n사본    "+p.copy.file.native()+L"\n보존    "+p.keep.file.native();
        pairs.push_back(p);
    }
    if(pairs.empty())return;
    S prompt=L"선택한 중복 APK "+to_wstring(pairs.size())+L"개를 휴지통으로 옮길까요?"+list;
    if(pairs.size()>3)prompt+=L"\n\n외 "+to_wstring(pairs.size()-3)+L"개";
    if(MessageBoxW(win,prompt.c_str(),L"사본 정리",MB_YESNO|MB_DEFBUTTON2|MB_ICONWARNING)!=IDYES)return;
    busy=true;
    task([this,pairs=move(pairs),owner=win]()mutable{
        size_t moved=0;
        Settings db;
        for(auto& p:pairs) {
            if(closing||!db.get(p.copy.file.native(),L"pin").empty())continue;
            try { if(p.recycle(owner))++moved; }catch(...){}
        }
        return [this,moved,n=pairs.size()]{
            busy=false;scan();
            tell(to_wstring(moved)+L"개 이동   ·   "+to_wstring(n-moved)+L"개 건너뜀");
        };
    });
}
void App::shift(int delta) {
    if(page==0)jump(mid(date,delta));
    if(page==1&&!folders.empty()){
        int n=int(folders.size());
        int i=int(std::find(folders.begin(),folders.end(),project)-folders.begin());
        choose(folders[(i+delta+n)%n]);
    }
    if(page==2){storageTab=(storageTab+delta+3)%3;scroll=0;marked.clear();}
    redraw();
}
void App::key(int k,bool ctrl){
    if(k==VK_ESCAPE){
        if(sheet==Rename)details(selected,selectedDay);
        else if(sheet!=None)closeSheet();
        else if(grab){grab=0;ReleaseCapture();redraw();}
        return;
    }
    if(k==VK_RETURN&&edit){
        if(sheet==Rename){
            auto title=single(query);
            if(title.empty())return;
            prefs->put(selected.key(),title,L"title");
            for(auto& a:feed.items)if(a.key()==selected.key())a.title=title;
            selected.title=title;details(selected,selectedDay);
        }else if(sheet==Find){
            for(auto a:feed.items)if(lower(a.title+L" "+agents[a.agent]+L" "+a.cwd.native()).find(lower(trim(query)))!=S::npos){details(a,0);break;}
        }
        return;
    }
    if(ctrl) {
        if(k>='1'&&k<='3')go(k-'1');
        if(k=='T'){go(0);jump(now());}
        if(k=='O')addProject();
        if(k=='F')openSheet(Find);
        if(k=='R'){refresh(true);loadProjects();inspected=false;}
        if(k=='Q')PostQuitMessage(0);
        if(k=='W')PostMessageW(win,WM_CLOSE,0,0);
        if(k==VK_OEM_COMMA)openSheet(Preferences);
        return;
    }
    if(sheet==None&&(k==VK_LEFT||k==VK_RIGHT))shift(k==VK_LEFT?-1:1);
    if(k==VK_UP||k==VK_DOWN||k==VK_PRIOR||k==VK_NEXT){
        scroll=clamp(scroll+(k==VK_UP?-64:k==VK_DOWN?64:k==VK_PRIOR?-260:260),0,limit);
        redraw();
    }
    if(k==VK_TAB&&!hits.empty()){
        int n=int(hits.size());focus=(focus+(GetKeyState(VK_SHIFT)<0?-1:1)+n)%n;redraw();
    }
    if((k==VK_RETURN||k==VK_SPACE)&&focus>=0&&focus<int(hits.size())){
        auto action=hits[focus].click;focus=-1;action();redraw();
    }
}
void App::mouse(UINT msg,float x,float y) {
    float diff=x-mouseX;mouseX=x;mouseY=y;
    int index=indexAt(x,y);
    if(msg==WM_LBUTTONDOWN) {
        pressed=index;focus=-1;dragged=false;velocity=0;
        if(index<0)return;
        grab=hits[index].rail;SetCapture(win);
        if(grab){dragStart=rails[grab].at(x);if(grab==4)dragStorage(dragStart);}
        redraw();
    }else if(msg==WM_MOUSEMOVE) {
        velocity=clamp(.65f*velocity+.035f*diff,-1.f,1.f);
        if(grab&&rails.count(grab)){
            dragged=true;
            if(grab==4)dragStorage(rails[4].at(x));
            redraw();
        }
        if(index!=hover){hover=index;redraw();}
        TRACKMOUSEEVENT t{sizeof(t),TME_LEAVE,win,0};TrackMouseEvent(&t);
        SetCursor(LoadCursorW(nullptr,index>=0?IDC_HAND:IDC_ARROW));
    }else if(msg==WM_LBUTTONUP) {
        auto id=grab,hitIndex=pressed;
        grab=0;pressed=-1;ReleaseCapture();
        if(id&&rails.count(id)){
            auto rail=rails[id];
            if(rail.area.pad(-35).has(x,y))rail.apply(rail.at(x));
        }else if(index>=0&&hitIndex==index){
            auto action=hits[index].click;action();
        }
        redraw();
    }
}
