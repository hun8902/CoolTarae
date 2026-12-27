#pragma once
#include "tools.h"
#include "paint.h"

using Action=std::function<void()>;
constexpr UINT readyMessage=WM_APP+1, trayMessage=WM_APP+2, showMessage=WM_APP+3;
constexpr wchar_t hostClass[]=L"CoolTarae.Host.1";
constexpr wchar_t viewClass[]=L"CoolTarae.Window.1";
struct Worker {
    std::deque<Action> todo,done;
    std::mutex lock;
    std::condition_variable cv;
    std::thread background;
    std::atomic<int> pending{0};
    void start(HWND host) {
        background=std::thread([this,host]{
            CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
            while(true) {
                Action job;
                {
                    std::unique_lock guard(lock);
                    cv.wait(guard,[&]{return closing||!todo.empty();});
                    if(closing)break;
                    job=move(todo.front());todo.pop_front();
                }
                job();
                PostMessageW(host,readyMessage,0,0);
            }
            CoUninitialize();
        });
    }
    void post(function<Action()> job, Action error){
        std::lock_guard guard(lock);
        ++pending;
        todo.emplace_back([this,job=move(job),error=move(error)] {
            Action response;
            try {response=job();} catch(...) {response=error;}
            std::lock_guard guard(lock);
            done.push_back(move(response));
        });
        cv.notify_one();
    }
    void deliver(){
        std::deque<Action> ready;
        {std::lock_guard guard(lock); ready.swap(done);}
        for(auto& a:ready){--pending;if(a)a();}
    }
    void stop() {
        {std::lock_guard guard(lock);closing=true;}
        cv.notify_all();
        if(background.joinable()) background.join();
    }
    ~Worker(){stop();}
};
bool systemValue(const wchar_t* key,bool fallback) {
    DWORD value=0,n=sizeof value;
    return RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
        key,RRF_RT_REG_DWORD,nullptr,&value,&n)==ERROR_SUCCESS?value!=0:fallback;
}
Path pickFolder(HWND parent,S title) {
    IFileOpenDialog* dlg=nullptr;
    Path result;
    if(SUCCEEDED(CoCreateInstance(CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&dlg)))) {
        dlg->SetOptions(FOS_PICKFOLDERS|FOS_FORCEFILESYSTEM|FOS_PATHMUSTEXIST|FOS_NOCHANGEDIR);
        dlg->SetTitle(title.c_str());
        IShellItem* item=nullptr;
        if(SUCCEEDED(dlg->Show(parent))&&SUCCEEDED(dlg->GetResult(&item))) {
            PWSTR path=nullptr;
            if(SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH,&path))) {result=path;CoTaskMemFree(path);}
            item->Release();
        }
        dlg->Release();
    }
    return result;
}
void openFolder(Path p,bool select=false) {
    if(select) p=p.parent_path();
    if(p.is_absolute()&&normal(p,true))
        ShellExecuteW(nullptr,L"open",p.c_str(),nullptr,nullptr,SW_SHOWNORMAL);
}
void copyText(HWND h,const S& s) {
    if(!OpenClipboard(h)) return;
    auto size=(s.size()+1)*sizeof(wchar_t);
    auto mem=GlobalAlloc(GMEM_MOVEABLE,size);
    if(mem) {
        auto ptr=GlobalLock(mem);
        if(ptr){memcpy(ptr,s.c_str(),size);GlobalUnlock(mem);EmptyClipboard();if(!SetClipboardData(CF_UNICODETEXT,mem))GlobalFree(mem);}
        else GlobalFree(mem);
    }
    CloseClipboard();
}
int popup(HWND h,const vector<S>& names,int check=-1) {
    auto menu=CreatePopupMenu();
    int i=0;
    for(auto& name:names){
        auto label=single(name.substr(0,94));
        for(size_t k=0;(k=label.find('&',k))!=S::npos;k+=2)label.insert(k,1,L'&');
        AppendMenuW(menu,(name.empty()?MF_SEPARATOR:MF_STRING)|(check==i?MF_CHECKED:0),i+1,label.c_str());++i;
    }
    POINT p{};GetCursorPos(&p);SetForegroundWindow(h);
    int n=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,h,nullptr);
    DestroyMenu(menu);PostMessageW(h,WM_NULL,0,0);return n-1;
}
struct Hit {
    Box area{};
    Action click;
    int rail=0, index=0;
};
struct Rail {
    Box area{};
    int count=0;
    function<void(int)> apply;
    int at(float x) const {return clamp(int((x-area.x)*count/area.w),0,count-1);}
};
enum Sheet {None,Details,Preferences,Calendar,Status,Find,Rename};
struct App {
    HWND host=nullptr,win=nullptr,edit=nullptr;
    HFONT editFont=nullptr;
    HBRUSH editBrush=nullptr;
    HICON icon=nullptr;
    ULONG_PTR graphicsToken=0;
    int cpuPercent=-1;
    uint64_t idleTicks=0,totalTicks=0;
    void sampleSystem(){
        FILETIME idle{},kernel{},user{};
        if(GetSystemTimes(&idle,&kernel,&user)){
            auto total=ticks(kernel)+ticks(user);
            if(totalTicks&&total>totalTicks)
                cpuPercent=clamp(int(100.-100.*double(ticks(idle)-idleTicks)/double(total-totalTicks)),0,100);
            totalTicks=total;idleTicks=ticks(idle);
        }
    }
    bool review=false, tray=false, trayDetails=true, dirty=true, dark=false, glass=true;
    UINT taskbar=RegisterWindowMessageW(L"TaskbarCreated");
    Worker worker;
    BitmapBuffer buffer;
    float dpi=1,W=922,H=704,L=46,R=876,B=830;
    vector<Hit> hits;
    map<int,Rail> rails;
    int grab=0,pressed=-1,hover=-1,focus=-1,dragStart=0;
    float mouseX=-1,mouseY=-1,velocity=0;
    bool dragged=false;
    Sheet sheet=None;
    int page=0,section=0,storageTab=0,appearance=0,settingsPage=0,filter=0;
    int scroll=0,limit=0,behind=0;
    Time date=mid(now()),endDay=date,month=date;
    std::atomic<int> scanId{0};
    int epoch=0,projectId=0,detailId=0;
    bool loading=false,scanning=false,inspected=false,busy=false;
    S query,notice,pendingKey;
    Session selected;
    Time selectedDay=0;
    Feed feed;
    Trail trail;
    vector<Path> folders,snapshots;
    Path project;
    set<S> pins,autos,marked;
    History git;
    Library lib;
    vector<int> visible;
    uint64_t lastAuto=0;
    std::unique_ptr<Settings> prefs;
    void redraw(){if(win) {dirty=true;InvalidateRect(win,nullptr,FALSE);}}
    void tell(S text){notice=move(text);if(win) SetTimer(win,4,3500,nullptr);redraw();}
    void theme(){
        dark=appearance==2||(!appearance&&!systemValue(L"AppsUseLightTheme",true));
        HIGHCONTRASTW hc{sizeof(hc)};
        SystemParametersInfoW(SPI_GETHIGHCONTRAST,sizeof(hc),&hc,0);
        BOOL animations=TRUE;
        SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animations,0);
        glass=systemValue(L"EnableTransparency",true)&&!(hc.dwFlags&HCF_HIGHCONTRASTON)&&animations;
        if(win){BOOL d=dark;DwmSetWindowAttribute(win,20,&d,sizeof d);}
        if(editBrush)DeleteObject(editBrush);
        editBrush=CreateSolidBrush(dark?RGB(41,41,43):RGB(255,255,255));
        redraw();
    }
    void task(function<Action()> work,S failure=L"작업을 마치지 못했습니다. 경로와 권한을 확인하세요.") {
        int e=epoch;
        worker.post([this,e,work=move(work)]{
            auto reply=work();
            return [this,e,reply=move(reply)]{if(e==epoch&&reply){reply();redraw();}};
        },[this,e,failure]{if(e==epoch){busy=false;loading=false;scanning=false;tell(failure);}});
    }
    void refresh(bool force=false){
        if(loading&&!force)return;
        loading=true;
        bool compact=!win;
        task([this,force,compact]() -> Action {
            static Watch last;
            static Time expires=0;
            if(!force&&!last.paths.empty()&&!last.changed()&&now()<expires)
                return [this]{loading=false;};
            Feed f;f.read(compact);
            last=move(f.watch);
            expires=mid(now(),1);
            for(auto& a:f.items) if(a.expires>now()) expires=min(expires,a.expires);
            return [this,f=move(f)]() mutable {
                loading=false;feed=move(f);updateTray();
                if(!pendingKey.empty()) {
                    S key=std::exchange(pendingKey,S{});
                    for(auto& a:feed.items) if(a.key()==key){details(a,0);break;}
                }
                if(win) {
                    if(feed.count(Active)) SetTimer(win,3,1000,nullptr);else KillTimer(win,3);
                }
            };
        });
    }
    void loadProjects(Path preferred={}) {
        task([this,preferred]() {
            Settings db;auto dirs=projects(db);
            return [this,dirs=move(dirs),preferred]() mutable {
                folders=move(dirs);
                Path p=preferred.empty()?project:preferred;
                if(std::find(folders.begin(),folders.end(),p)==folders.end()) p=folders.empty()?Path{}:folders.front();
                project=p;inspected=false;
                if(page==1) inspect();
                if(page==2||(page==1&&section==2))scan();
            };
        });
    }
    void inspect(){
        int id=++projectId;
        git={};snapshots.clear();
        if(project.empty())return;
        task([this,p=project,id,sec=section] {
            History history;vector<Path> v;
            if(sec==1)history.read(p);
            if(sec==3)v=versions(p);
            return [this,id,history=move(history),v=move(v)]()mutable{
                if(id==projectId){git=move(history);snapshots=move(v);}
            };
        });
        if(section==2&&!inspected&&!scanning)scan();
    }
    void scan(){
        int id=++scanId;scanning=true;marked.clear();redraw();
        task([this,dirs=folders,locks=pins,id]{
            Library l;try{l.scan(dirs,locks,{&scanId,id});}catch(...){if(scanId==id)throw;}
            return [this,l=move(l),id]()mutable {
                if(id==scanId){visible.clear();grab=0;lib=move(l);scanning=false;inspected=true;marked.clear();}
            };
        });
    }
    void autosave(){
        if(autos.empty()||worker.pending||GetTickCount64()-lastAuto<300000)return;
        lastAuto=GetTickCount64();
        task([this,paths=autos]{
            for(auto& p:paths)saveSnapshot(p,true);
            return [this]{if(win&&page==1&&section==3)inspect();};
        },L"스냅샷 자동 저장을 마치지 못했습니다.");
    }
    void show();
    void hide();
    void updateTray();
    void trayMenu();
    void input(S initial);
    void closeSheet();
    void details(Session a,Time day);
    void openSheet(Sheet which);
    void openAgent(int a);
    void addProject();
    void exportNote();
    void settingsMore();
    void inspectApk(Path p);
    void recycle();
    void shift(int delta);
    void key(int k,bool ctrl);
    void jump(Time day) {
        date=min(mid(day),mid(now()));
        if(date>endDay||date<mid(endDay,-6))endDay=date;
        scroll=0;redraw();
    }
    void go(int n){
        closeSheet();page=n;scroll=0;focus=-1;hover=-1;
        if(n==1)inspect();
        if(n==2&&!inspected&&!scanning)scan();
        redraw();
    }
    void choose(Path p){project=p;scroll=0;inspect();redraw();}
    void hit(Box b,Action act,int id=0,int i=0){hits.push_back({b,move(act),id,i});}
    int indexAt(float x,float y){
        for(int i=int(hits.size())-1;i>=0;i--) if(hits[i].area.has(x,y))return i;
        return -1;
    }
    void render();
    void draw(Canvas&);
    void journal(Canvas&);
    void shelf(Canvas&);
    void storage(Canvas&);
    void overlay(Canvas&);
    void button(Canvas&,Box,S,Action,bool pill=false,bool primary=false);
    void tabs(Canvas&,int,Box,const vector<S>&,int,function<void(int)>);
    void entries(Canvas&,Box,vector<std::pair<Time,int>>,bool day);
    void row(Canvas&,Box,int,Time,bool);
    void dragStorage(int i);
    void mouse(UINT msg,float x,float y);
};
inline App* app=nullptr;
