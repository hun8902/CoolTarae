#include "base.h"
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR args,int) {
    if(S(args)!=L"--review") return 0;
    Path dir=Path(env(L"TEMP"))/(L"CoolTarae-"+to_wstring(GetCurrentProcessId()));
    if(!fs::create_directory(dir)) return 1;
    std::ofstream report(dir/L"report.txt");
    loc.init(dir);
    Db d;
    report<<"Windows SQLite "<<sqlite3_libversion()<<"\n"<<Memory().report()<<"\n";
    return d.first("select json_extract(?, '$.test')",{L"{\"test\":\"한글\"}"})==L"한글"?0:2;
}
