#include "actions.h"
#include "checks.h"

void App::updateTray() {
    NOTIFYICONDATAW data{sizeof(data)};
    data.hWnd=host;data.uID=1;data.uFlags=NIF_ICON|NIF_TIP|NIF_MESSAGE;
    data.hIcon=icon;data.uCallbackMessage=trayMessage;
    S tip=L"CoolTarae";
    if(trayDetails)tip+=L"   ·   작업 중 "+to_wstring(feed.count(Active))+L"   ·   확인 필요 "+to_wstring(feed.count(Ask));
    wcscpy_s(data.szTip,tip.c_str());
    if(!Shell_NotifyIconW(tray?NIM_MODIFY:NIM_ADD,&data)){
        tray=Shell_NotifyIconW(NIM_ADD,&data)!=FALSE;
    }else tray=true;
}
void App::trayMenu(){
    vector<S> labels{L"CoolTarae 열기",L""},keys;
    for(auto& a:feed.items)if(a.live()||keys.size()<3){
        labels.push_back(states[a.state]+L"   ·   "+a.title);keys.push_back(a.key());
        if(keys.size()>=16)break;
    }
    int n=int(labels.size());
    labels.insert(labels.end(),{L"",L"설정",L"CoolTarae 종료"});
    auto index=popup(win?win:host,labels);
    if(index==n+2){PostQuitMessage(0);return;}
    if(index<0)return;
    if(index>=2&&index<n)pendingKey=keys[index-2];
    show();
    if(index==n+1)openSheet(Preferences);
    if(!pendingKey.empty())refresh(true);
}
void App::show() {
    if(win) {ShowWindow(win,SW_RESTORE);SetForegroundWindow(win);return;}
    ++epoch;
    gp::GdiplusStartupInput graphics;
    require(gp::GdiplusStartup(&graphicsToken,&graphics,nullptr)==gp::Ok,"graphics");
    sampleSystem();
    prefs=std::make_unique<Settings>();
    appearance=clamp(_wtoi(prefs->get(L"theme").c_str()),0,2);
    trayDetails=prefs->get(L"details")!=L"0";
    pins=prefs->keys(L"pin");autos=prefs->keys(L"auto");
    date=endDay=mid(now());page=0;section=storageTab=filter=0;
    dpi=review?1.f:GetDpiForSystem()/96.f;
    RECT work{};SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0);
    RECT rect{0,0,int(922*dpi),int(704*dpi)};
    AdjustWindowRectExForDpi(&rect,WS_OVERLAPPEDWINDOW,FALSE,0,UINT(96*dpi));
    int w=rect.right-rect.left,h=rect.bottom-rect.top;
    if(!review){w=min(w,int(work.right-work.left));h=min(h,int(work.bottom-work.top));}
    win=CreateWindowExW(0,viewClass,L"CoolTarae",WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,
          work.left+(work.right-work.left-w)/2,work.top+(work.bottom-work.top-h)/2,w,h,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    require(win!=nullptr,"window");
    if(!review)dpi=GetDpiForWindow(win)/96.f;
    theme();dirty=true;
    ShowWindow(win,SW_SHOWNORMAL);UpdateWindow(win);
    SetForegroundWindow(win);
    loadProjects();refresh(true);
}
void App::hide() {
    if(!win)return;
    ++epoch;++scanId;
    closeSheet();
    DestroyWindow(win);win=nullptr;
    if(editBrush){DeleteObject(editBrush);editBrush=nullptr;}
    buffer.freeSurface();
    if(graphicsToken){gp::GdiplusShutdown(graphicsToken);graphicsToken=0;}
    prefs.reset();
    hits={};hits.shrink_to_fit();rails.clear();lib={};git={};feed={};pins.clear();marked.clear();
    folders.clear();folders.shrink_to_fit();snapshots.clear();snapshots.shrink_to_fit();visible.clear();visible.shrink_to_fit();
    query.clear();notice.clear();pressed=hover=focus=-1;grab=scroll=limit=0;
    scanning=inspected=busy=loading=false;
    if(!closing)refresh(true);
}
LRESULT CALLBACK windowProc(HWND h,UINT msg,WPARAM wp,LPARAM lp) try {
    auto& a=*app;
    if(h==a.host) {
        if(msg==a.taskbar){a.tray=false;a.updateTray();return 0;}
        switch(msg){
        case readyMessage:a.worker.deliver();return 0;
        case WM_TIMER:
            if(!a.tray)a.updateTray();
            if(a.win)a.sampleSystem();
            a.refresh();a.autosave();return 0;
        case showMessage:a.show();return 0;
        case trayMessage:
            if(lp==WM_LBUTTONDBLCLK)a.show();
            else if(lp==WM_RBUTTONUP||lp==WM_LBUTTONUP)a.trayMenu();
            return 0;
        case WM_CLOSE:case WM_ENDSESSION:PostQuitMessage(0);return 0;
        }
    }else if(h==a.win){
        switch(msg){
        case WM_CLOSE:
            if(a.busy){a.tell(L"진행 중인 파일 작업이 끝나면 창을 닫을 수 있습니다");return 0;}
            if(!a.tray&&!a.review)PostQuitMessage(0);
            else a.hide();
            return 0;
        case WM_ERASEBKGND:return 1;
        case WM_PAINT:{
            PAINTSTRUCT ps{};auto dc=BeginPaint(h,&ps);
            a.render();
            auto& b=a.buffer;
            if(b.dc)BitBlt(dc,0,0,b.width,b.height,b.dc,0,0,SRCCOPY);
            EndPaint(h,&ps);return 0;
        }
        case WM_DPICHANGED:{
            a.dpi=HIWORD(wp)/96.f;RECT r=*(RECT*)lp;
            SetWindowPos(h,nullptr,r.left,r.top,r.right-r.left,r.bottom-r.top,SWP_NOZORDER|SWP_NOACTIVATE);
            a.redraw();return 0;
        }
        case WM_GETMINMAXINFO:{
            auto m=(MINMAXINFO*)lp;m->ptMinTrackSize={LONG(714*a.dpi),LONG(596*a.dpi)};return 0;
        }
        case WM_SIZE:
            if(wp==SIZE_MINIMIZED){a.buffer.freeSurface();a.dirty=true;return 0;}
            if(a.edit) {
                float w=LOWORD(lp)/a.dpi,high=HIWORD(lp)/a.dpi;
                float B=min(1000.f,w-(w<790?58.f:92.f));
                bool find=a.sheet==Find;
                MoveWindow(a.edit,int((find?(w-B)/2+47:w/2-228)*a.dpi),int((find?81:high/2-18)*a.dpi),int((find?B-65:456)*a.dpi),int(27*a.dpi),TRUE);
            }
            a.redraw();return 0;
        case WM_SETTINGCHANGE:case WM_THEMECHANGED:a.theme();return 0;
        case WM_COMMAND:
            if(a.edit&&HWND(lp)==a.edit&&HIWORD(wp)==EN_CHANGE) {
                wchar_t text[256]={};GetWindowTextW(a.edit,text,256);a.query=text;a.scroll=0;a.redraw();
            }
            return 0;
        case WM_CTLCOLOREDIT:
            SetTextColor(HDC(wp),a.dark?RGB(248,248,248):RGB(27,27,27));
            SetBkColor(HDC(wp),a.dark?RGB(41,41,43):RGB(255,255,255));return LRESULT(a.editBrush);
        case WM_LBUTTONDOWN:case WM_LBUTTONUP:case WM_MOUSEMOVE:
            a.mouse(msg,GET_X_LPARAM(lp)/a.dpi,GET_Y_LPARAM(lp)/a.dpi);return 0;
        case WM_CAPTURECHANGED:a.grab=0;a.pressed=-1;a.redraw();return 0;
        case WM_MOUSELEAVE:a.hover=-1;a.redraw();return 0;
        case WM_MOUSEWHEEL:
            a.scroll=clamp(a.scroll-GET_WHEEL_DELTA_WPARAM(wp)*86/WHEEL_DELTA,0,a.limit);a.redraw();return 0;
        case WM_KEYDOWN:a.key(int(wp),GetKeyState(VK_CONTROL)<0);return 0;
        case WM_TIMER:
            if(wp==4){KillTimer(h,4);a.notice.clear();}
            if(!IsIconic(h))a.redraw();return 0;
        }
    }
    return DefWindowProcW(h,msg,wp,lp);
} catch(...) {
    if(!app->review)MessageBoxW(h,L"작업을 완료하지 못했습니다. 파일 접근 권한을 확인해 주세요.",L"CoolTarae",MB_ICONWARNING);
    return 0;
}
void dispatch(MSG& m) {
    if(app->edit&&m.hwnd==app->edit&&m.message==WM_KEYDOWN&&(m.wParam==VK_RETURN||m.wParam==VK_ESCAPE)){
        app->key(int(m.wParam),false);return;
    }
    TranslateMessage(&m);DispatchMessageW(&m);
}
#include "review.h"

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR args,int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32|LOAD_LIBRARY_SEARCH_USER_DIRS);
    App state;app=&state;
    state.review=S(args)==L"--review";
    Handle singleton;
    if(!state.review) {
        singleton.h=CreateMutexW(nullptr,FALSE,L"Local\\CoolTarae.Native.1");
        if(GetLastError()==ERROR_ALREADY_EXISTS){
            if(auto host=FindWindowW(hostClass,L"CoolTarae"))PostMessageW(host,showMessage,0,0);
            return 0;
        }
    }
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);

    std::ofstream report;
    int result=0;
    try {
        Path test;
        if(state.review) {
            test=Path(env(L"TEMP"))/(L"CoolTarae-"+to_wstring(GetCurrentProcessId()));
            require(fs::create_directory(test),"test folder");report.open(test/L"report.txt");
        }
        loc.init(test);
        if(state.review) {
            report<<"Windows SQLite "<<sqlite3_libversion()<<"\n";
            fixture(report);
        }
        state.icon=LoadIconW(instance,MAKEINTRESOURCEW(1));
        WNDCLASSEXW wc{sizeof(wc)};
        wc.lpfnWndProc=windowProc;wc.hInstance=instance;wc.hIcon=state.icon;
        wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
        wc.lpszClassName=hostClass;RegisterClassExW(&wc);
        wc.lpszClassName=viewClass;wc.style=CS_HREDRAW|CS_VREDRAW;RegisterClassExW(&wc);
        state.host=CreateWindowExW(WS_EX_TOOLWINDOW,hostClass,L"CoolTarae",WS_POPUP,0,0,0,0,nullptr,nullptr,instance,nullptr);
        require(state.host!=nullptr,"host");
        state.worker.start(state.host);
        SetTimer(state.host,1,5000,nullptr);
        state.lastAuto=GetTickCount64();state.show();state.updateTray();
        if(state.review)review(test,report);
        else {
            MSG m;
            while(GetMessageW(&m,nullptr,0,0)>0)dispatch(m);
        }
    }catch(const std::exception& ex){
        result=1;
        if(state.review)report<<"Failure: "<<ex.what()<<"\n";
        else MessageBoxW(nullptr,L"CoolTarae를 시작할 수 없습니다. 사용자 데이터 폴더를 확인하세요.",L"CoolTarae",MB_ICONERROR);
    }
    state.worker.stop();
    state.hide();
    NOTIFYICONDATAW n{sizeof(n)};n.hWnd=state.host;n.uID=1;
    if(state.tray)Shell_NotifyIconW(NIM_DELETE,&n);
    if(state.host)DestroyWindow(state.host);
    CoUninitialize();
    return result;
}
