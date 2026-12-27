#pragma once
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <commctrl.h>
#include <dwmapi.h>
#include <bcrypt.h>
#include <psapi.h>
#include <objidl.h>
#include <gdiplus.h>
#if __has_include(<winsqlite/winsqlite3.h>)
#include <winsqlite/winsqlite3.h>
#else
#include <winsqlite3.h>
#endif
#include <array>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <map>
#include <set>
#include <thread>
#include <condition_variable>
#include <mutex>
#include <functional>
#include <deque>
#include <atomic>
#include <memory>
#include <ctime>
#include <vector>
#include <string>
#include <stdexcept>
#include <utility>

namespace fs = std::filesystem;
using Path = fs::path;
using S = std::wstring;
using Str = std::string;
using Time = time_t;
using std::to_wstring;
using std::vector;
using std::max;
using std::min;
using std::clamp;
using std::move;
using std::set;
using std::map;
using std::function;

S wide(const Str& s) {
    S w(MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),nullptr,0),0);
    if(!w.empty()) MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),w.data(),int(w.size()));
    return w;
}
Str utf8(const S& s) {
    Str u(WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),nullptr,0,nullptr,nullptr),0);
    if(!u.empty()) WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),u.data(),int(u.size()),nullptr,nullptr);
    return u;
}
S env(const wchar_t* name) {
    S s(GetEnvironmentVariableW(name,nullptr,0),0);
    if(!s.empty()) s.resize(GetEnvironmentVariableW(name,s.data(),DWORD(s.size())));
    return s;
}
S lower(S s) { if(!s.empty()) CharLowerBuffW(s.data(),DWORD(s.size())); return s; }
S trim(S s) {
    s.erase(s.find_last_not_of(L"\r\n\t ")+1);
    s.erase(0,s.find_first_not_of(L"\r\n\t "));
    return s;
}
S single(S s) {
    for(auto& c:s) if(c<32) c=L' ';
    return trim(s);
}
S number(double d) { wchar_t b[64]; swprintf_s(b,L"%.1f",d); return b; }
S bytes(uint64_t n) {
    if(n>=1000000000) return number(n/1e9)+L" GB";
    if(n>=1000000) return number(n/1e6)+L" MB";
    return to_wstring((n+999)/1000)+L" KB";
}
tm local(Time t) {
    tm d{};
    if(t>0 && t<32503680000LL) localtime_s(&d,&t);
    return d;
}
Time exampleTime=0;
Time now() { return exampleTime?exampleTime:time(nullptr); }
Time mid(Time t,int offset=0) {
    tm d=local(t); d.tm_hour=d.tm_min=d.tm_sec=0; d.tm_mday+=offset; d.tm_isdst=-1;
    return mktime(&d);
}
S stamp(Time t,const wchar_t* fmt=L"%m.%d %H:%M") {
    tm d=local(t); wchar_t b[100]={};
    if(!t || !wcsftime(b,100,fmt,&d)) return L"";
    return b;
}
Time seconds(Time t) { return t>100000000000LL?t/1000:t; }
Time iso(const S& s) {
    tm d{};
    if(swscanf_s(s.c_str(),L"%d-%d-%dT%d:%d:%d",&d.tm_year,&d.tm_mon,&d.tm_mday,&d.tm_hour,&d.tm_min,&d.tm_sec)!=6) return 0;
    d.tm_year-=1900; --d.tm_mon; return _mkgmtime(&d);
}
uint64_t ticks(FILETIME t) { return uint64_t(t.dwHighDateTime)<<32 | t.dwLowDateTime; }
Time modified(const Path& p) {
    WIN32_FILE_ATTRIBUTE_DATA a{};
    if(!GetFileAttributesExW(p.c_str(),GetFileExInfoStandard,&a)) return 0;
    return Time(ticks(a.ftLastWriteTime)/10000000)-11644473600LL;
}
bool present(const Path& p) { return GetFileAttributesW(p.c_str())!=INVALID_FILE_ATTRIBUTES; }
bool normal(const Path& p,bool directory=false) {
    auto a=GetFileAttributesW(p.c_str());
    return a!=INVALID_FILE_ATTRIBUTES && !(a&FILE_ATTRIBUTE_REPARSE_POINT) && (!!(a&FILE_ATTRIBUTE_DIRECTORY)==directory);
}
bool under(const Path& p,const Path& parent) {
    if(parent.empty()) return false;
    auto r=lower(parent.lexically_normal().native());
    if(!r.ends_with(L"\\")) r+=L'\\';
    return lower(p.lexically_normal().native()).starts_with(r);
}
Str readBytes(const Path& p,size_t limit,bool tail=false) {
    if(!normal(p)) return {};
    std::ifstream f(p,std::ios::binary|std::ios::ate);
    if(!f) return {};
    auto n=f.tellg();
    if(n<0 || (!tail && size_t(n)>limit)) return {};
    size_t len=min(limit,size_t(n)); f.seekg(tail?size_t(n)-len:0);
    Str s(len,0); f.read(s.data(),len); s.resize(size_t(f.gcount())); return s;
}
void require(bool ok,const char* msg) { if(!ok) throw std::runtime_error(msg); }
Path known(REFKNOWNFOLDERID id, Path fallback) {
    PWSTR v=nullptr;
    if(SUCCEEDED(SHGetKnownFolderPath(id,KF_FLAG_DONT_VERIFY,nullptr,&v))) {
        fallback=v; CoTaskMemFree(v);
    }
    return fallback;
}
struct Locations {
    Path home, data, docs, codex, claude, desktop, gemini;
    void init(Path test={}) {
        home=test.empty()?known(FOLDERID_Profile,env(L"USERPROFILE")):test;
        data=(test.empty()?known(FOLDERID_LocalAppData,home/L"AppData/Local"):home/L"Local")/L"CoolTarae";
        docs=test.empty()?known(FOLDERID_Documents,home/L"Documents"):home/L"Documents";
        codex=home/L".codex"; claude=home/L".claude";
        if(test.empty()) {
            if(Path(env(L"CODEX_HOME")).is_absolute()) codex=env(L"CODEX_HOME");
            if(Path(env(L"CLAUDE_CONFIG_DIR")).is_absolute()) claude=env(L"CLAUDE_CONFIG_DIR");
        }
        desktop=(test.empty()?known(FOLDERID_RoamingAppData,home/L"AppData/Roaming"):home/L"Roaming")/L"Claude/claude-code-sessions";
        gemini=home/L".gemini/antigravity/conversation_summaries.db";
        fs::create_directories(data);
    }
} loc;
S displayPath(const Path& p) {
    if(!under(p,loc.home))return p.native();
    return L"~\\"+p.lexically_relative(loc.home).wstring();
}
struct Row {
    sqlite3_stmt* s;
    S operator[](int i) const {
        auto p=sqlite3_column_text(s,i);
        return p?wide(reinterpret_cast<const char*>(p)):S{};
    }
    Time num(int i) const {return sqlite3_column_int64(s,i);}
};
struct Db {
    sqlite3* db=nullptr;
    explicit Db(Path p=L":memory:",bool write=false) {
        bool mem=p==L":memory:";
        if(!write&&!mem&&!normal(p)) return;
        if(sqlite3_open_v2(utf8(p.wstring()).c_str(),&db,(mem||write)?SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE:SQLITE_OPEN_READONLY,nullptr)!=SQLITE_OK){
            sqlite3_close(db); db=nullptr; return;
        }
        sqlite3_busy_timeout(db,150);
        sqlite3_exec(db,"pragma cache_size=-384; pragma trusted_schema=off;",nullptr,nullptr,nullptr);
    }
    Db(const Db&)=delete;
    ~Db() { if(db) sqlite3_close(db); }
    bool rows(const Str& sql, function<void(Row)> visit={}, const vector<S>& args={}) {
        sqlite3_stmt* q=nullptr;
        if(!db||sqlite3_prepare_v2(db,sql.c_str(),-1,&q,nullptr)!=SQLITE_OK) return false;
        std::unique_ptr<sqlite3_stmt,decltype(&sqlite3_finalize)> cleanup(q,sqlite3_finalize);
        int i=0;
        for(auto& a:args) {
            Str u=utf8(a);
            if(sqlite3_bind_text(q,++i,u.data(),int(u.size()),SQLITE_TRANSIENT)!=SQLITE_OK) return false;
        }
        int rc;
        while((rc=sqlite3_step(q))==SQLITE_ROW) if(visit) visit({q});
        return rc==SQLITE_DONE;
    }
    S first(const Str& sql,const vector<S>& args={}) {
        S value; rows(sql,[&](Row r){value=r[0];},args); return value;
    }
};
struct Memory {
    uint64_t cpu=0,working=0,priv=0,ms=GetTickCount64();
    Memory(){
        PROCESS_MEMORY_COUNTERS_EX m{}; FILETIME a,b,c,d;
        if(GetProcessMemoryInfo(GetCurrentProcess(),(PROCESS_MEMORY_COUNTERS*)&m,sizeof(m))){
            priv=m.PrivateUsage; working=m.WorkingSetSize;
        }
        if(GetProcessTimes(GetCurrentProcess(),&a,&b,&c,&d)) cpu=ticks(c)+ticks(d);
    }
    Str report() const {return "working_set="+std::to_string(working)+" private_bytes="+std::to_string(priv);}
};
