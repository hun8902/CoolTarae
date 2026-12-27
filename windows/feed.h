#pragma once
#include "base.h"

struct Settings : Db {
    Settings(): Db(loc.data/L"settings.sqlite",true) {
        require(rows("CREATE TABLE IF NOT EXISTS prefs(kind text,k text,v text,primary key(kind,k))"),"settings");
    }
    S get(S key,S group=L"app") {
        return first("SELECT v FROM prefs WHERE kind=? AND k=?",{group,key});
    }
    void put(S key,S val,S group=L"app") {
        bool ok=val.empty()?rows("DELETE FROM prefs WHERE kind=? AND k=?",{}, {group,key})
                           :rows("INSERT OR REPLACE INTO prefs VALUES(?,?,?)",{}, {group,key,val});
        require(ok,"settings write");
    }
    set<S> keys(S group) {
        set<S> out;
        rows("SELECT k FROM prefs WHERE kind=?",[&](Row r){out.insert(r[0]);},{group});
        return out;
    }
};
struct Watch {
    map<Path,std::pair<uint64_t,uint64_t>> paths;
    static std::pair<uint64_t,uint64_t> signature(const Path& p) {
        WIN32_FILE_ATTRIBUTE_DATA a{};
        if(!GetFileAttributesExW(p.c_str(),GetFileExInfoStandard,&a)) return {};
        return {ticks(a.ftLastWriteTime),uint64_t(a.nFileSizeHigh)<<32|a.nFileSizeLow};
    }
    void add(const Path& p) {paths[p]=signature(p);}
    void database(const Path& p) {add(p); add(p.wstring()+L"-wal");}
    bool changed() const {
        for(auto& [p,s]:paths) if(s!=signature(p)) return true;
        return false;
    }
};
template<class F> void listDir(const Path& dir,F f) {
    if(!normal(dir,true)) return;
    std::error_code ec;
    for(fs::directory_iterator i(dir,fs::directory_options::skip_permission_denied,ec),end;i!=end&&!ec;i.increment(ec))
        f(i->path());
}
void tailLines(const Path& p,size_t bytes,function<bool(const S&)> visit) {
    auto s=readBytes(p,bytes,true);
    size_t end=s.size();
    while(end) {
        auto pos=s.rfind('\n',end-1), start=pos+1;
        if(end>start && end-start<300000 && visit(wide(s.substr(start,end-start)))) return;
        if(!start) break;
        end=pos;
    }
}
Path nativePath(S s) {
    if(s.starts_with(L"file:///")) {
        wchar_t path[4096]; DWORD size=4096;
        if(SUCCEEDED(PathCreateFromUrlW(s.c_str(),path,&size,0))) s=path;
    }
    if(s.starts_with(L"\\\\?\\")&&s.size()>6&&s[5]==L':') s.erase(0,4);
    return Path(s).make_preferred();
}
enum State {Recorded,Active,Ask,Done,Stopped,Failed,Idle};
const S states[]={L"기록됨",L"작업 중",L"확인 필요",L"응답 완료",L"중단됨",L"오류",L"대기 중"};
const S agents[]={L"Codex",L"Claude",L"Antigravity"};
struct Session {
    int agent=0;
    S id,title;
    Path cwd,log;
    Time when=0,start=0,expires=0;
    State state=Recorded;
    S key() const {return agents[agent]+L"/"+id;}
    bool live() const {return state==Active||state==Ask;}
    bool matches(const Path& p) const {
        if(p.empty()) return false;
        if(lower(cwd.native())==lower(p.native())||under(cwd,p)) return true;
        S text=lower(title+L" "+cwd.native()), name=p.filename().wstring(), alias;
        for(auto c:name) {
            if(!alias.empty()&&iswupper(c)) alias+=L' ';
            alias+=c==L'-'?L' ':c;
        }
        return name.size()>=2 && (text.find(lower(name))!=S::npos||text.find(lower(alias))!=S::npos);
    }
};
struct Day {
    int bin[24]{};
    map<int,Time> last;
};
struct Feed {
    vector<Session> items;
    map<Time,Day> days;
    int usage=-1; Time reset=0;
    Watch watch;
    int count(State s) const {
        return int(std::count_if(items.begin(),items.end(),[s](const Session& a){return a.state==s;}));
    }
    void codex(Db& history,Db& json,bool compact) {
        Path path=loc.codex/L"state_5.sqlite";
        watch.database(path);
        Db db(path);
        auto collect=[&](Row r) {
            Session a{0,r[0],single(r[1]),nativePath(r[2]),nativePath(r[4]),seconds(r.num(3))};
            if(a.title.empty()) a.title=L"Codex 작업";
            history.rows("SELECT status,started_at,completed_at FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1",
                [&](Row t){
                    a.start=seconds(t.num(1));
                    auto status=t[0];
                    if(status==L"inProgress") {
                        watch.add(a.log);
                        a.expires=max(a.start,modified(a.log))+1800;
                        if(a.expires>now()) a.state=Active;
                    } else if(status==L"completed") a.state=Done;
                    else if(status==L"failed") a.state=Failed;
                    else if(status==L"interrupted") a.state=Stopped;
                },{a.id});
            if(!compact&&items.empty()) {
                watch.add(a.log);
                tailLines(a.log,131072,[&](const S& line){
                    if(line.size()>25000||line.find(L"token_count")==S::npos) return false;
                    json.rows("select json_extract(?1,'$.payload.rate_limits.primary.used_percent'),json_extract(?1,'$.payload.rate_limits.primary.resets_at')",
                        [&](Row j){if(j.num(1)>now()){usage=int(j.num(0));reset=j.num(1);}},{line});
                    return usage>=0;
                });
            }
            items.push_back(move(a));
        };
        Str end=",cwd,updated_at,rollout_path FROM threads WHERE archived=0 AND coalesce(source,'') NOT LIKE '%subagent%' ORDER BY updated_at DESC LIMIT 180";
        if(!db.rows("SELECT id,substr(coalesce(nullif(name,''),title),1,115)"+end,collect)&&items.empty())
            db.rows("SELECT id,substr(title,1,115)"+end,collect);
    }
    void claude(Db& json) {
        map<S,Session> logs;
        auto dirs=loc.claude/L"projects";
        watch.add(dirs);
        listDir(dirs,[&](Path d){
            if(!normal(d,true)) return;
            watch.add(d);
            listDir(d,[&](Path p){
                if(p.extension()!=L".jsonl"||!normal(p)) return;
                S id=p.stem().wstring();
                logs[id]={1,id,L"",{},p,modified(p)};
            });
        });
        function<void(Path,int)> meta=[&](Path d,int depth){
            watch.add(d);
            listDir(d,[&](Path p){
                if(depth&&normal(p,true)){meta(p,depth-1);return;}
                if(!p.filename().native().starts_with(L"local_")||p.extension()!=L".json") return;
                watch.add(p);
                json.rows("select json_extract(?1,'$.cliSessionId'),json_extract(?1,'$.title'),json_extract(?1,'$.cwd'),"
                    "json_extract(?1,'$.lastActivityAt'),json_extract(?1,'$.latestUserFrameAt'),json_extract(?1,'$.lastTurnEdgeAt'),"
                    "json_extract(?1,'$.interruptedAwaitingPerson'),json_extract(?1,'$.isArchived')",
                    [&](Row r){
                        if(r[0].empty()) return;
                        auto& a=logs[r[0]];
                        a.agent=1;a.id=r[0];a.cwd=nativePath(r[2]);a.title=single(r[1]);
                        a.when=r.num(7)?-1:max(a.when,seconds(r.num(3)));
                        a.start=seconds(r.num(4));
                        if(r.num(6)) a.state=Ask;
                        else if(a.start>seconds(r.num(5))&&a.start+180>now()){a.state=Active;a.expires=a.start+180;}
                    },{wide(readBytes(p,1048576))});
            });
        };
        meta(loc.desktop,2);
        vector<Session*> recent;
        for(auto& [id,a]:logs) if(a.when>0) recent.push_back(&a);
        std::sort(recent.begin(),recent.end(),[](auto a,auto b){return a->when>b->when;});
        if(recent.size()>180) recent.resize(180);
        for(auto ptr:recent) {
            auto& a=*ptr;
            bool found=false;
            if(!a.log.empty()) {
                watch.add(a.log);
                tailLines(a.log,65536,[&](const S& line){
                    json.rows("select json_extract(?1,'$.type'),json_extract(?1,'$.timestamp'),json_extract(?1,'$.cwd'),"
                              "json_extract(?1,'$.message.stop_reason'),substr(coalesce(json_extract(?1,'$.message.content[0].text'),"
                              "case when json_type(?1,'$.message.content')='text' then json_extract(?1,'$.message.content') end),1,115)",
                    [&](Row r){
                        if(r[0]!=L"user"&&r[0]!=L"assistant") return;
                        Time t=iso(r[1]);
                        if(!found) {
                            if(a.cwd.empty()) a.cwd=nativePath(r[2]);
                            if(t>0) a.when=max(a.start,t);
                            if(a.state==Recorded) {
                                if(r[3]==L"end_turn") a.state=Done;
                                else if(t+180>now()) {a.state=Active;a.expires=t+180;}
                            }
                            found=true;
                        }
                        if(r[0]==L"user"&&a.title.empty()&&!r[4].starts_with(L"<")) a.title=single(r[4]);
                    },{line});
                    return found&&!a.title.empty();
                });
            }
            if(a.title.empty()) a.title=L"Claude Code 작업";
            items.push_back(move(a));
        }
    }
    void read(bool compact=false) {
        Db json;
        auto file=loc.codex/L"thread_history_1.sqlite";
        watch.database(file);
        Db hist(file);
        codex(hist,json,compact);
        claude(json);
        watch.database(loc.gemini);
        Db gem(loc.gemini);
        gem.rows("SELECT conversation_id,substr(title,1,115),json_extract(workspace_uris,'$[0]'),strftime('%s',last_modified_time),status,killed,not_fully_idle,strftime('%s',last_user_input_time) FROM conversation_summaries WHERE parent_conversation_id='' ORDER BY last_modified_time DESC LIMIT 120",
        [&](Row r){
            Session a{2,r[0],single(r[1]),nativePath(r[2]),{},r.num(3),r.num(7)};
            if(r.num(5)) a.state=Stopped;
            else if(r[4].ends_with(L"_IDLE")&&!r.num(6)) a.state=Idle;
            else if(a.when+300>now()) {a.state=Active; a.expires=a.when+300;}
            items.push_back(move(a));
        });
        std::sort(items.begin(),items.end(),[](auto& a,auto& b){return a.when>b.when;});
        if(compact) {
            vector<Session> brief;
            for(auto& a:items) if(brief.size()<3||a.live()){
                a.cwd.clear(); a.log.clear(); a.title.resize(min(a.title.size(),size_t(64)));
                brief.push_back(move(a));
            }
            items.swap(brief);
            return;
        }
        map<S,int> ids;
        Settings prefs;
        map<S,S> titles;
        prefs.rows("select k,v from prefs where kind='title'",[&](Row r){titles[r[0]]=r[1];});
        for(int i=0;i<int(items.size());++i) {
            auto& a=items[i];
            if(titles.count(a.key())) a.title=titles[a.key()];
            if(!a.agent) ids[a.id]=i;
        }
        hist.rows("SELECT thread_id,started_at,completed_at FROM thread_turns WHERE started_at>0 ORDER BY started_at DESC LIMIT 50000",
            [&](Row r){
                auto id=ids.find(r[0]); if(id==ids.end()) return;
                Time a=seconds(r.num(1)), b=max(a,seconds(r.num(2)));
                auto da=mid(a),db=mid(b); int i=id->second;
                days[da].bin[local(a).tm_hour]++;
                if(da!=db||local(a).tm_hour!=local(b).tm_hour) days[db].bin[local(b).tm_hour]++;
                auto& first=days[da].last[i]; first=max(first,a);
                auto& last=days[db].last[i]; last=max(last,b);
            });
        for(int i=0;i<int(items.size());++i) {
            auto& a=items[i];if(a.when<=0) continue;
            auto& day=days[mid(a.when)];
            if(!day.last.count(i)) {day.bin[local(a.when).tm_hour]++;day.last[i]=a.when;}
            else if(a.live()) day.last[i]=max(day.last[i],a.when);
        }
    }
};
struct Trail {
    struct Message { Time when; S role,text; };
    vector<Message> notes;
    set<S> files;
    void read(const Session& a,Time date) {
        if(a.agent==0) {
            Db db(loc.codex/L"thread_history_1.sqlite");
            Str range=date?" AND created_at_ms>="+std::to_string(date*1000)+" AND created_at_ms<"+std::to_string(mid(date,1)*1000):"";
            db.rows("SELECT item_type,created_at_ms,CASE WHEN item_type='userMessage' THEN substr(json_extract(item_json,'$.content[0].text'),1,400) ELSE substr(json_extract(item_json,'$.text'),1,800) END FROM thread_items WHERE thread_id=? "+range+
                " AND item_type IN ('userMessage','agentMessage') AND json_valid(item_json) ORDER BY rollout_ordinal DESC LIMIT 24",
                [&](Row r){auto s=trim(r[2]);if(!s.empty()&&s[0]!='<') notes.push_back({r.num(1)/1000,r[0]==L"userMessage"?L"나":L"Codex",s});},{a.id});
            db.rows("SELECT DISTINCT json_extract(c.value,'$.path') FROM thread_items i, json_each(i.item_json,'$.changes') c WHERE i.thread_id=? "+range+
                " AND i.item_type='fileChange' AND json_extract(i.item_json,'$.status')='completed' LIMIT 100",
                [&](Row r){if(!r[0].empty()) files.insert(r[0]);},{a.id});
        } else if(a.agent==1) {
            Db db;
            tailLines(a.log,1500000,[&](const S& line){
                db.rows("SELECT json_extract(?1,'$.message.role'),json_extract(?1,'$.timestamp'),"
                    "substr(case when json_type(?1,'$.message.content')='text' then json_extract(?1,'$.message.content') else "
                    "(select json_extract(value,'$.text') from json_each(?1,'$.message.content') where json_extract(value,'$.type')='text' limit 1) end,1,800)",
                    [&](Row r){
                        S s=trim(r[2]);
                        if(notes.size()<16&&!s.empty()&&s[0]!='<'&&(r[0]==L"user"||r[0]==L"assistant"))
                            notes.push_back({iso(r[1]),r[0]==L"user"?L"나":L"Claude",s});
                    },{line});
                if(line.find(L"file_path")!=S::npos)
                    db.rows("select json_extract(value,'$.input.file_path') from json_each(?1,'$.message.content') where json_extract(value,'$.name') in ('Edit','Write','MultiEdit')",
                        [&](Row r){if(!r[0].empty()) files.insert(r[0]);},{line});
                return false;
            });
        }
    }
};
