#pragma once
#include "library.h"

// Launch only an absolute application. Never use cmd.exe or search a project's working directory.
Path executable(S name) {
    vector<Path> roots={Path(env(L"ProgramFiles"))/L"Git/cmd",Path(env(L"LOCALAPPDATA"))/L"Programs/Git/cmd"};
    if(name==L"adb.exe"||name==L"aapt.exe") {
        for(Path sdk:{Path(env(L"ANDROID_SDK_ROOT")),Path(env(L"ANDROID_HOME")),Path(env(L"LOCALAPPDATA"))/L"Android/Sdk"}) {
            if(!sdk.is_absolute()) continue;
            roots.push_back(sdk/L"platform-tools");
            vector<Path> builds;
            listDir(sdk/L"build-tools",[&](auto p){builds.push_back(p);});
            std::sort(builds.rbegin(),builds.rend());
            roots.insert(roots.end(),builds.begin(),builds.end());
        }
    }
    std::wistringstream in(env(L"PATH")); S dir;
    while(std::getline(in,dir,L';')) if(!dir.empty()) roots.emplace_back(dir);
    for(auto& root:roots) if(root.is_absolute()&&normal(root/name)) return root/name;
    return {};
}
S run(const Path& program,S args) {
    if(!program.is_absolute()) return {};
    SECURITY_ATTRIBUTES sa{sizeof(sa),nullptr,TRUE};
    Handle reader,writer,input(CreateFileW(L"NUL",GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,&sa,OPEN_EXISTING,0,nullptr));
    if(!CreatePipe(&reader.h,&writer.h,&sa,0)||!SetHandleInformation(reader.h,HANDLE_FLAG_INHERIT,0)) return {};
    STARTUPINFOW start{sizeof(start)};PROCESS_INFORMATION proc{};
    start.dwFlags=STARTF_USESTDHANDLES;start.hStdOutput=start.hStdError=writer.h;start.hStdInput=input.h;
    S cmd=L"\""+program.native()+L"\" "+args;
    if(!CreateProcessW(program.c_str(),cmd.data(),nullptr,nullptr,TRUE,CREATE_NO_WINDOW,nullptr,program.parent_path().c_str(),&start,&proc)) return {};
    Handle thread(proc.hThread),process(proc.hProcess);writer.close();
    Str output;auto until=GetTickCount64()+10000;
    for(;;) {
        if(GetTickCount64()>until||closing){TerminateProcess(process.h,1);return {};}
        DWORD n=0;
        if(PeekNamedPipe(reader.h,nullptr,0,nullptr,&n,nullptr)&&n) {
            char buf[8192];
            if(!ReadFile(reader.h,buf,min(n,DWORD(sizeof buf)),&n,nullptr)) break;
            if(output.size()<512*1024) output.append(buf,n);
        } else if(WaitForSingleObject(process.h,15)==WAIT_OBJECT_0) {
            if(!PeekNamedPipe(reader.h,nullptr,0,nullptr,&n,nullptr)||!n) break;
        }
    }
    DWORD status=1;
    GetExitCodeProcess(process.h,&status);
    return status?S{}:wide(output);
}
struct History {
    vector<S> changes,commits;
    bool valid=false;
    void read(const Path& root) {
        auto git=executable(L"git.exe");
        if(!present(root/L".git")||git.empty()||root.native().find(L'"')!=S::npos) return;
        S prefix=L"--no-optional-locks -c core.fsmonitor=false -c core.hooksPath=NUL -c core.quotepath=false -c color.ui=false -C \""+root.native()+L"\" ";
        auto status=run(git,prefix+L"status --porcelain=v1 --branch --ignore-submodules=all");
        valid=!status.empty();
        std::wistringstream data(status); S line;
        while(std::getline(data,line)) if(!line.starts_with(L"##")&&!trim(line).empty()) changes.push_back(trim(line));
        std::wistringstream log(run(git,prefix+L"log --no-show-signature -6 --date=short --format=\"%h  %ad   %s\""));
        while(std::getline(log,line)) if(!trim(line).empty()) commits.push_back(trim(line));
    }
};
S handoff(const Path& p,const History& git,const Feed& feed,const Library& lib) {
    S out=L"# "+p.filename().wstring()+L" · "+stamp(now(),L"%Y-%m-%d %H:%M")+L"\n\n"+p.native()+L"\n\n## Git 변경\n";
    if(!git.valid) out+=L"\nGit 정보를 확인할 수 없습니다.\n";
    for(auto& v:git.changes) out+=L"- "+v+L"\n";
    out+=L"\n## 최근 커밋\n";
    for(auto& v:git.commits) out+=L"- "+v+L"\n";
    out+=L"\n## 관련 대화\n";
    for(auto& a:feed.items) if(a.matches(p)) out+=L"- "+stamp(a.when)+L"  "+agents[a.agent]+L" · "+a.title+L"\n";
    out+=L"\n## 빌드\n";
    for(auto& f:lib.files) if(under(f.file,p)) out+=L"- "+f.file.native()+L"\n";
    return out;
}
S between(const S& text,S before,S after) {
    auto start=text.find(before);if(start==S::npos)return {};
    start+=before.size(); auto end=text.find(after,start);
    return text.substr(start,end-start);
}
S apkVersion(Path path) {
    auto data=run(executable(L"aapt.exe"),L"dump badging \""+path.native()+L"\"");
    S package=between(data,L"package: name='",L"'"), version=between(data,L"versionName='",L"'"), code=between(data,L"versionCode='",L"'");
    if(package.empty()||package.find_first_not_of(L"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._")!=S::npos)
        return L"버전을 읽을 수 없습니다. Android SDK aapt와 APK를 확인하세요.";
    S out=package+L"\nAPK   "+version+L"  ("+code+L")\n";
    auto adb=executable(L"adb.exe");
    auto devices=run(adb,L"devices");
    if(devices.find(L"\tdevice")==S::npos||devices.find(L"\tdevice")!=devices.rfind(L"\tdevice"))
        return out+L"승인된 기기 한 대와 adb가 필요합니다.";
    auto info=run(adb,L"shell dumpsys package "+package);
    S installed=trim(between(info,L"versionName=",L"\n")), installedCode=between(info,L"versionCode=",L" ");
    return out+(installedCode.empty()?L"기기에 설치된 버전을 찾을 수 없습니다.":L"기기   "+installed+L"  ("+installedCode+L")"+(installedCode==code?L" · 동일한 버전 코드":L" · 다른 버전 코드"));
}
