#pragma once
void pump(int ms,bool idle=false) {
    ULONGLONG until=GetTickCount64()+ms;
    while(GetTickCount64()<until) {
        MSG m;
        while(PeekMessageW(&m,nullptr,0,0,PM_REMOVE)){
            require(m.message!=WM_QUIT,"unexpected quit");
            dispatch(m);
        }
        if(idle&&!app->worker.pending)return;
        MsgWaitForMultipleObjects(0,nullptr,FALSE,DWORD(min<ULONGLONG>(100,until>GetTickCount64()?until-GetTickCount64():0)),QS_ALLINPUT);
    }
    if(idle)require(!app->worker.pending,"worker timeout");
}
void review(Path dir,std::ostream& out) {
    auto& a=*app;
    auto settle=[&]{pump(30000,true);a.redraw();UpdateWindow(a.win);a.render();};
    auto shot=[&](S name){a.hover=-1;settle();a.buffer.png(dir/(name+L".png"));};
    auto click=[&](UINT event,int x,int y){SendMessageW(a.win,event,0,MAKELPARAM(x,y));settle();};
    settle();
    require(a.feed.items.size()==182&&a.W>900&&a.H>685,"initial screen");
    a.appearance=1;a.theme();a.glass=true;
    a.hover=-1;
    shot(L"journal");
    out<<"open "<<Memory().report()<<", tray registration="<<a.tray<<"\n"<<std::flush;
    click(WM_LBUTTONDOWN,810,169);click(WM_MOUSEMOVE,565,163);
    shot(L"days");click(WM_LBUTTONUP,565,163);
    require(a.date==mid(now(),-2),"day selection");
    a.jump(now());settle();
    click(WM_LBUTTONDOWN,369,649);click(WM_MOUSEMOVE,443,649);shot(L"lens");
    click(WM_LBUTTONUP,443,649);require(a.page==1,"dock drag");
    auto p=loc.home/L"Developer/Daylight";
    a.choose(p.make_preferred());shot(L"projects");
    click(WM_LBUTTONDOWN,170,250);click(WM_LBUTTONUP,170,250);
    require(a.section==1&&a.git.valid,"Git tab");shot(L"git");
    a.key('3',true);shot(L"storage");
    require(a.lib.pairs.size()==14,"APK scan");
    click(WM_LBUTTONDOWN,62,150);click(WM_MOUSEMOVE,212,150);click(WM_LBUTTONUP,212,150);
    require(a.marked.size()==3,"range selection");
    a.key('1',true);a.appearance=2;a.theme();shot(L"night");
    for(auto item:a.feed.items)if(item.key()==L"Codex/0"){a.details(item,mid(now()));break;}
    shot(L"detail-night");require(a.trail.notes.size()==2,"details");
    a.appearance=1;a.theme();shot(L"detail");
    a.closeSheet();a.openSheet(Find);SetWindowTextW(a.edit,L"사진");settle();
    require(a.query==L"사진","search input");a.key(VK_RETURN,false);settle();
    require(a.sheet==Details,"search result");a.openSheet(Rename);SetWindowTextW(a.edit,L"새 제목");a.key(VK_RETURN,false);
    require(a.selected.title==L"새 제목","title");
    a.closeSheet();a.openSheet(Preferences);shot(L"settings");a.closeSheet();
    a.dpi=1.5f;SetWindowPos(a.win,nullptr,0,0,1230,980,SWP_NOMOVE|SWP_NOZORDER);
    shot(L"dpi150");
    RECT actual{};GetClientRect(a.win,&actual);
    auto dock=a.rails.at(1);
    out<<"150% client "<<actual.right<<" x "<<actual.bottom<<", logical "<<a.W<<" x "<<a.H<<"\n";
    require(fabsf(a.W*1.5f-actual.right)<1&&fabsf(a.H*1.5f-actual.bottom)<1&&
        dock.area.x>0&&dock.area.x+dock.area.w+80<a.W&&dock.area.cy()>290,"150% DPI layout");
    int targetX=int(dock.area.cx()*1.5f),targetY=int(dock.area.cy()*1.5f);
    click(WM_LBUTTONDOWN,targetX,targetY);click(WM_LBUTTONUP,targetX,targetY);
    require(a.page==1,"scaled dock hit test");
    a.dpi=1.f;
    out<<"Day and lens drags, Git, storage range, search, title edit, detail and settings: pass\n"<<std::flush;
    SendMessageW(a.win,WM_CLOSE,0,0);
    pump(30000,true);
    require(!a.win&&!a.buffer.dc&&a.feed.items.size()<10&&a.lib.files.empty(),"close to tray");
    pump(2000);
    Memory first;
    out<<"closed "<<first.report()<<"\n";
    int seconds=120;
    for(int i=0;i<seconds/5;i++){pump(5000);out<<"t+"<<(i+1)*5<<"s "<<Memory().report()<<"\n"<<std::flush;}
    Memory last;
    out<<"elapsed_ms="<<last.ms-first.ms<<" cpu_100ns="<<last.cpu-first.cpu
       <<" one_core_percent="<<double(last.cpu-first.cpu)/double(last.ms-first.ms)/100<<"\n";
    {
        Db history(loc.codex/L"thread_history_1.sqlite",true);
        require(history.rows("update thread_turns set status='completed' where thread_id='0'"),"fixture update");
    }
    a.refresh();pump(15000,true);
    require(!a.feed.count(Active)&&a.feed.count(Ask)==1,"tray changed event");
    out<<"tray refresh after fixture change: pass\n";
    SendMessageW(a.host,showMessage,0,0);settle();
    require(a.win&&a.feed.items.size()==182&&a.buffer.dc,"reopening");
    out<<"reopen "<<Memory().report()<<" pass\n";
}
