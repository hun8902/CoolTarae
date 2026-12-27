#pragma once
#include "feed.h"

vector<Path> projects(Settings& prefs) {
    vector<Path> out;
    auto hidden=prefs.keys(L"hide");
    set<S> seen;
    auto add=[&](Path p) {
        if(normal(p,true)&&!hidden.count(p.native())&&seen.insert(lower(p.native())).second) out.push_back(p);
    };
    for(auto& p:prefs.keys(L"folder")) add(p);
    for(auto name:{L"Developer",L"Projects",L"macapp",L"android",L"Sites",L"source/repos",L"AndroidStudioProjects"}) {
        listDir(loc.home/name,[&](Path p){
            if(!normal(p,true)) return;
            for(auto& root:{p,p/L"프로젝트"}) {
                for(auto f:{L".git",L"Package.swift",L"build.gradle",L"build.gradle.kts",L"package.json",L"pyproject.toml",L"Cargo.toml",L"Sources",L"CMakeLists.txt"})
                    if(present(root/f)){add(root);return;}
            }
        });
    }
    return out;
}
std::atomic<bool> closing{false};
struct ScanToken {
    const std::atomic<int>* generation=nullptr;
    int id=0;
    bool cancelled() const {return closing||(generation&&generation->load()!=id);}
};
template<class F> void walk(const Path& root,bool source,F visitor,ScanToken token={}) {
    if(!normal(root,true)||root==root.root_path()) return;
    static const set<S> skip={L"node_modules",L"pods",L"vendor",L"deriveddata",L"venv",L"__pycache__",L"third_party",L"coverage",L"appdata",L"caches"};
    static const set<S> skippedSource={L"build",L"dist",L"out",L"archives",L"generated",L"bin",L"obj",L"target"};
    std::error_code ec;
    for(fs::recursive_directory_iterator i(root,fs::directory_options::skip_permission_denied,ec),end; i!=end&&!ec;i.increment(ec)) {
        if(token.cancelled()) throw std::runtime_error("scan cancelled");
        auto& p=i->path();
        auto attr=GetFileAttributesW(p.c_str());
        auto name=lower(p.filename().native());
        if((attr&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_OFFLINE|FILE_ATTRIBUTE_SYSTEM|FILE_ATTRIBUTE_HIDDEN))||
            name.starts_with(L".")||skip.count(name)||(source&&skippedSource.count(name))||i.depth()>45) {
            i.disable_recursion_pending(); continue;
        }
        if(!(attr&FILE_ATTRIBUTE_DIRECTORY)) visitor(p);
    }
    if(source&&ec) throw std::runtime_error("read tree");
}
struct Handle {
    HANDLE h=INVALID_HANDLE_VALUE;
    Handle()=default;
    explicit Handle(HANDLE v):h(v){}
    Handle(const Handle&)=delete;
    void close() { if(h&&h!=INVALID_HANDLE_VALUE) CloseHandle(h); h=INVALID_HANDLE_VALUE; }
    ~Handle(){close();}
};
struct Sha {
    BCRYPT_ALG_HANDLE provider=nullptr; BCRYPT_HASH_HANDLE hash=nullptr;
    Sha(){
        if(BCryptOpenAlgorithmProvider(&provider,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0)
            BCryptCreateHash(provider,&hash,nullptr,0,nullptr,0,0);
    }
    void add(const char* data,size_t len){
        require(hash && BCryptHashData(hash,(PUCHAR)data,ULONG(len),0)>=0,"SHA input");
    }
    S finish() {
        unsigned char b[32];
        require(hash && BCryptFinishHash(hash,b,sizeof b,0)>=0,"SHA finish");
        S out; const wchar_t* chars=L"0123456789abcdef";
        for(auto a:b) {out+=chars[a>>4];out+=chars[a&15];}
        return out;
    }
    ~Sha(){ if(hash) BCryptDestroyHash(hash); if(provider) BCryptCloseAlgorithmProvider(provider,0); }
};
S digest(const Str& s) {Sha h;h.add(s.data(),s.size());return h.finish();}
void createFile(const Path& p,const Str& bytes) {
    Handle file(CreateFileW(p.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr));
    DWORD wrote=0;
    require(file.h!=INVALID_HANDLE_VALUE&&WriteFile(file.h,bytes.data(),DWORD(bytes.size()),&wrote,nullptr)&&wrote==bytes.size(),"save");
}
Path vault(Path p) {return loc.data/L"Versions"/digest(utf8(lower(p.native()))).substr(0,24);}
vector<Path> versions(Path p) {
    vector<Path> v;
    listDir(vault(p),[&](Path x){if(x.extension()==L".list"&&normal(x)) v.push_back(x);});
    std::sort(v.rbegin(),v.rend());
    return v;
}
bool sourceFile(const Path& p) {
    static const set<S> exts={L".swift",L".m",L".mm",L".h",L".kt",L".kts",L".java",L".js",L".ts",L".tsx",L".jsx",L".css",L".html",L".scss",L".vue",L".svelte",L".py",L".rb",L".rs",L".go",L".c",L".cpp",L".hpp",L".gradle",L".xml",L".cs",L".xaml",L".rc"};
    if(!exts.count(lower(p.extension().native()))) return false;
    auto name=lower(p.filename().native());
    for(auto x:{L"secret",L"password",L"credential",L"private-key",L"google-services",L"token.",L"apikey",L"keystore",L"config.local"})
        if(name.find(x)!=S::npos) return false;
    return true;
}
bool saveSnapshot(Path p,bool automatic=false) {
    auto prev=versions(p);
    if(automatic&&prev.size()>=25) return false;
    Path base=vault(p),dir=base/L"Files";
    fs::create_directories(dir);
    uint64_t total=0;
    set<Str> lines;
    walk(p,true,[&](const Path& f) {
        if(!sourceFile(f)) return;
        auto n=fs::file_size(f);
        if(n>=2000000) return;
        total+=n;
        require(total<=125000000&&lines.size()<12000,"source size");
        Str contents=readBytes(f,2000000);
        require(contents.size()==n,"read source");
        S key=digest(contents);
        if(!present(dir/key)) createFile(dir/key,contents);
        lines.insert(utf8(key)+"\t"+utf8(f.lexically_relative(p).native())+"\n");
    });
    require(!lines.empty(),"empty source");
    Str manifest;
    for(auto& line:lines) manifest+=line;
    if(!prev.empty()&&manifest==readBytes(prev.front(),16777216)) return false;
    FILETIME t; GetSystemTimeAsFileTime(&t);
    Path version=base/(to_wstring(ticks(t))+L".list"),tmp=version.wstring()+L".tmp";
    createFile(tmp,manifest);fs::rename(tmp,version);
    return true;
}
Path restore(Path version,Path dest) {
    Path out=dest/(L"CoolTarae-"+stamp(now(),L"%Y%m%d-%H%M%S")+L"-"+to_wstring(GetTickCount64()%100000));
    require(normal(dest,true)&&fs::create_directory(out),"destination");
    std::istringstream rows(readBytes(version,16777216));Str line;int count=0;uint64_t size=0;
    while(std::getline(rows,line)) {
        require(line.size()>65&&line[64]=='\t'&&++count<=12000,"manifest");
        S sum=wide(line.substr(0,64)),rel=wide(line.substr(65));
        Path name(rel);
        require(sum.find_first_not_of(L"0123456789abcdef")==S::npos&&rel.find_first_of(L":/")==S::npos&&
                rel.find(L'\0')==S::npos&&!name.has_root_path()&&sourceFile(name),"restore entry");
        for(auto& part:name) require(!part.empty()&&part.native().front()!=L'.'&&part.native().back()!=L'.'&&part.native().back()!=L' ',"invalid path");
        Path target=out/name;
        auto data=readBytes(version.parent_path()/L"Files"/sum,2000000);
        size+=data.size();
        require(size<=125000000&&digest(data)==sum&&normal(version.parent_path()/L"Files"/sum)&&under(target,out),"corrupt version");
        fs::create_directories(target.parent_path());
        require(under(fs::canonical(target.parent_path()),fs::canonical(out))||fs::equivalent(out,target.parent_path()),"unsafe parent");
        createFile(target,data);
    }
    require(count>0,"empty snapshot");
    return out;
}
struct Artifact {
    Path file;
    uint64_t size=0,mtime=0,identity=0; DWORD volume=0;
    S sum;
    bool apk() const {return lower(file.extension().native())==L".apk";}
    bool disposable() const {
        if(!apk()||GetDriveTypeW(file.root_path().c_str())!=DRIVE_FIXED) return false;
        auto p=lower(file.native());
        for(auto s:{L"\\releases\\",L"\\설치파일\\",L"\\backup\\",L"\\archive\\",L"\\배포\\",L"\\백업\\"})
            if(p.find(s)!=S::npos) return false;
        return p.find(L"\\build\\outputs\\apk\\")!=S::npos||
            (under(file,loc.docs/L"Codex")&&p.find(L"\\work\\")!=S::npos);
    }
    bool identify(HANDLE h) {
        BY_HANDLE_FILE_INFORMATION a{};
        if(!GetFileInformationByHandle(h,&a)||a.nNumberOfLinks!=1||(a.dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT)) return false;
        size=uint64_t(a.nFileSizeHigh)<<32|a.nFileSizeLow;
        mtime=ticks(a.ftLastWriteTime);identity=uint64_t(a.nFileIndexHigh)<<32|a.nFileIndexLow;
        volume=a.dwVolumeSerialNumber;
        return identity!=0;
    }
    bool same(const Artifact& f) const {return volume==f.volume&&identity==f.identity&&mtime==f.mtime&&size==f.size;}
    bool verify(Handle& h,bool initial=false,ScanToken token={}) {
        if(!normal(file)) return false;
        for(Path d=file.parent_path();d!=d.root_path();d=d.parent_path()) if(!normal(d,true)) return false;
        h.h=CreateFileW(file.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_SEQUENTIAL_SCAN|FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        Artifact current;
        if(!current.identify(h.h)||!same(current)) return false;
        Sha hash;
        vector<char> buf(512*1024);
        DWORD n; uint64_t length=0;
        for(;;) {
            if(token.cancelled()||!ReadFile(h.h,buf.data(),DWORD(buf.size()),&n,nullptr)) return false;
            if(n==0) break;
            hash.add(buf.data(),n);length+=n;
        }
        if(!length||length!=size) return false;
        auto value=hash.finish();
        if(initial) sum=value;
        return sum==value;
    }
};
struct Pair {
    Artifact copy,keep;
    bool validate(Handle& a,Handle& b) {
        return copy.disposable()&&keep.apk()&&copy.size==keep.size&&copy.sum==keep.sum&&
            (copy.identity!=keep.identity||copy.volume!=keep.volume)&&keep.verify(b)&&copy.verify(a);
    }
    bool recycle(HWND owner) {
        Handle a,b;
        if(!validate(a,b)) return false;
        IFileOperation* op=nullptr;
        IShellItem* file=nullptr;
        if(FAILED(CoCreateInstance(CLSID_FileOperation,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&op)))) return false;
        BOOL aborted=TRUE;
        bool ok=SUCCEEDED(SHCreateItemFromParsingName(copy.file.c_str(),nullptr,IID_PPV_ARGS(&file)))&&
            SUCCEEDED(op->SetOwnerWindow(owner))&&SUCCEEDED(op->SetOperationFlags(FOFX_RECYCLEONDELETE|FOF_ALLOWUNDO|FOF_WANTNUKEWARNING))&&
            SUCCEEDED(op->DeleteItem(file,nullptr));
        a.close(); // The confirmation and hashes precede the move. Keep the original locked.
        if(ok) ok=SUCCEEDED(op->PerformOperations())&&SUCCEEDED(op->GetAnyOperationsAborted(&aborted))&&!aborted;
        if(file) file->Release();op->Release();
        return ok&&!present(copy.file);
    }
};
struct Library {
    vector<Artifact> files;
    vector<Pair> pairs;
    uint64_t freeSpace=0;
    void scan(vector<Path> roots,const set<S>& pins,ScanToken token={},bool allRoots=true) {
        ULARGE_INTEGER available{};
        if(GetDiskFreeSpaceExW(loc.home.c_str(),&available,nullptr,nullptr)) freeSpace=available.QuadPart;
        if(allRoots){roots.push_back(loc.docs/L"Codex");roots.push_back(loc.home/L"android");}
        set<S> seen;
        map<uint64_t,vector<int>> bySize;
        for(auto& root:roots) walk(root,false,[&](const Path& p){
            auto ext=lower(p.extension().native());
            if((ext!=L".apk"&&ext!=L".aab")||!seen.insert(lower(p.native())).second) return;
            Artifact f{Path(p).make_preferred()};
            Handle h(CreateFileW(p.c_str(),FILE_READ_ATTRIBUTES,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,nullptr));
            bool safe=f.identify(h.h);
            if(!safe) {std::error_code e;f.size=fs::file_size(p,e);if(e)return;}
            if(allRoots&&safe&&f.size&&f.apk()) bySize[f.size].push_back(int(files.size()));
            files.push_back(move(f));
        },token);
        auto candidate=[&](int i){return files[i].disposable()&&!pins.count(files[i].file.native());};
        for(auto& [n,index]:bySize) {
            if(token.cancelled())return;
            if(index.size()<2||std::none_of(index.begin(),index.end(),candidate)) continue;
            map<S,vector<int>> groups;
            for(int i:index) {
                Handle h;
                if(token.cancelled())return;
                try {if(files[i].verify(h,true,token)) groups[files[i].sum].push_back(i);} catch(...) {}
            }
            for(auto& [hash,ids]:groups) {
                int keep=ids.front();
                for(int i:ids) {
                    if(!candidate(i)) {keep=i;break;}
                    if(files[i].mtime>files[keep].mtime) keep=i;
                }
                for(int i:ids) if(i!=keep&&candidate(i)) pairs.push_back({files[i],files[keep]});
            }
        }
        std::sort(pairs.begin(),pairs.end(),[](auto& a,auto& b){return a.copy.size>b.copy.size;});
        std::sort(files.begin(),files.end(),[](auto& a,auto& b){return a.mtime>b.mtime;});
    }
};
