#pragma once
#include "tools.h"

Path fixture(std::ostream& report) {
    exampleTime=mid(now())+17*3600+3*60;
    Path p=loc.home/L"Developer/Daylight";
    fs::create_directories(p/L"src"); fs::create_directories(loc.codex);
    fs::create_directories(loc.gemini.parent_path());
    fs::create_directories(loc.desktop/L"account/work");
    fs::create_directories(loc.claude/L"projects/test");
    for(auto folder:{L"Mori",L"Field Notes",L"Tide",L"Orbit"}) {
        Path d=p.parent_path()/folder;
        fs::create_directories(d/L"Sources");
    }
    createFile(p/L"src/PhotoDetails.cpp","void open() {}");
    createFile(p/L"src/password.cpp","ignored");
    createFile(p/L"CMakeLists.txt","# test");
    auto git=executable(L"git.exe");
    run(git,L"init \""+p.native()+L"\"");
    auto pref=L"-C \""+p.native()+L"\" ";
    run(git,pref+L"add CMakeLists.txt");
    run(git,pref+L"-c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false -c core.hooksPath=NUL commit -m \"사진을 날짜별로 묶기\"");
    History history;history.read(p);
    require(history.valid&&!history.changes.empty()&&!history.commits.empty(),"git fixture");
    Settings prefs;
    require(projects(prefs).size()==5,"project discovery");
    require(saveSnapshot(p)&&!saveSnapshot(p,true),"snapshot dedup");
    auto version=versions(p).at(0);
    auto restored=restore(version,loc.home);
    require(!present(restored/L"src/password.cpp")&&readBytes(restored/L"src/PhotoDetails.cpp",128)=="void open() {}","snapshot restore");
    report<<"Git, discovery, snapshot, exclusion, restore: pass\n"<<std::flush;
    Db db(loc.codex/L"state_5.sqlite",true), hist(loc.codex/L"thread_history_1.sqlite",true),gem(loc.gemini,true),json;
    db.rows("create table threads(id,name,title,cwd,updated_at,rollout_path,archived,source)");
    hist.rows("create table thread_turns(thread_id,started_at integer,completed_at integer,status,rollout_ordinal integer)");
    hist.rows("create index turns on thread_turns(thread_id,rollout_ordinal)");
    hist.rows("create table thread_items(thread_id,item_type,created_at_ms integer,item_json,rollout_ordinal)");
    gem.rows("create table conversation_summaries(conversation_id,title,workspace_uris,last_modified_time,status,killed,not_fully_idle,last_user_input_time,parent_conversation_id)");
    const S names[]={L"이번 주에 찍은 사진을 날짜별로 묶기",L"지도에서 선택한 장소에 메모 남기기",L"해 질 무렵 알림 시각 조정",L"가로 모드에서 자막 여백 수정",L"오프라인 기록 다시 불러오기",L"사진 촬영 위치 표시",L"재생 대기열 편집",L"기록 목록에서 날짜 찾기"};
    Time t=now(),base=t;
    for(int i=0;i<180;i++){
        S id=to_wstring(i);
        Time when=i?base-(i%8)*2520-5820-(i/8)*86400:t;
        auto dir=i%4==2?p.parent_path()/L"Tide":i%4==1?p.parent_path()/L"Field Notes":p;
        db.rows("insert into threads values(?,?,?,?,?,?,0,'app')",{}, {id,L"",names[i%8],dir.native(),to_wstring(when),L""});
        for(int j=0;j<24;j++) {
            Time hit=j?mid(t,-1-(i+j)%35)+3600*(8+(i*j)%13):when;
            hist.rows("insert into thread_turns values(?,?,?,?,?)",{}, {id,to_wstring(hit-165),to_wstring(hit),i||j?L"completed":L"inProgress",to_wstring(25-j)});
        }
    }
    hist.rows(R"(insert into thread_items values('0','userMessage',?,'{"content":[{"text":"사진을 날짜별로 정리해 주세요."}]}',1))",{}, {to_wstring(t*1000)});
    hist.rows(R"(insert into thread_items values('0','agentMessage',?,'{"text":"날짜별로 사진을 묶고 촬영 시각 순으로 정렬했습니다."}',2))",{}, {to_wstring(t*1000)});
    hist.rows(R"(insert into thread_items values('0','fileChange',?,'{"status":"completed","changes":[{"path":"src/PhotoDetails.cpp"}]}',3))",{}, {to_wstring(t*1000)});
    auto meta=json.first("select json_object('cliSessionId','mori','title','재생 목록 순서를 바꿔도 이어서 듣기','cwd',?,'lastActivityAt',cast(? as int),'interruptedAwaitingPerson',1)",{(p.parent_path()/L"Mori").native(),to_wstring((t-3480)*1000)});
    createFile(loc.desktop/L"account/work/local_1.json",utf8(meta));
    createFile(loc.claude/L"projects/test/mori.jsonl",R"({"type":"user","message":{"role":"user","content":"순서 변경"}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","name":"Edit","input":{"file_path":"src/player.ts"}}]}})");
    gem.rows("insert into conversation_summaries values('gem','사진을 열 때 촬영 위치 함께 표시',json_array(?),datetime(?,'unixepoch'),'AGENT_IDLE',0,0,datetime(?,'unixepoch'),'')",{}, {p.native(),to_wstring(t-5940),to_wstring(t-5940)});
    Feed feed;feed.read();
    require(feed.items.size()==182&&feed.days.size()>=7&&feed.count(Ask)==1&&feed.count(Active)==1,"activity");
    int tests=0;
    for(auto& a:feed.items) {
        if(a.key()==L"Codex/0") { Trail trail;trail.read(a,mid(t));require(trail.notes.size()==2&&trail.files.size()==1,"Codex details");++tests;}
        if(a.agent==1) {Trail trail;trail.read(a,0);require(trail.notes.size()==1&&trail.files.size()==1,"Claude details");++tests;}
        if(a.agent==2&&a.state==Idle&&a.matches(p)) ++tests;
    }
    require(tests==3,"three feeds");
    report<<"182 sessions, 4320 turns, day bins, statuses, messages and changed paths: pass\n"<<std::flush;
    fs::create_directories(p/L"build/outputs/apk");
    fs::create_directories(p/L"releases");
    for(int i=0;i<15;i++) {
        S name=L"Daylight-"+to_wstring(27-i)+L".apk";
        Str content(240000-i*15000,char('A'+i));
        createFile(p/L"releases"/name,content);
        createFile(p/L"build/outputs/apk"/name,content);
    }
    createFile(p/L"build/outputs/apk/Release.aab","protected");
    std::atomic<int> generation{2};
    bool cancelled=false;
    try {Library stale;stale.scan({p},{},{&generation,1});}catch(const std::runtime_error&){cancelled=true;}
    require(cancelled,"stale scan");
    Library lib; lib.scan({p},{});
    report<<"files="<<lib.files.size()<<" pairs="<<lib.pairs.size()<<"\n";

    require(lib.files.size()==31&&lib.pairs.size()==15,"duplicate grouping");
    auto pair=lib.pairs.front();
    {Handle a,b;require(pair.validate(a,b),"hash check");}
    Library pinned;pinned.scan({p},{pair.copy.file.native()});
    require(pinned.pairs.size()==14,"pin");
    require(handoff(p,history,feed,lib).find(L"Daylight-27.apk")!=S::npos,"handoff");
    {std::ofstream f(pair.keep.file,std::ios::binary);f<<"changed";}
    {Handle a,b;require(!pair.validate(a,b),"changed keeper");}
    report<<"APK, AAB, pin, handoff and changed keeper refusal: pass (no recycle operation)\n"<<std::flush;
    return p;
}
