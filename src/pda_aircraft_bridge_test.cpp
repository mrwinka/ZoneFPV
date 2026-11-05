#define wmain bridgeMain
#include "input.cpp"
#undef wmain
#include <cassert>

namespace {
constexpr pdaSettings::Integer epoch=1700000000000ULL,session=1700000000000123ULL;
void put(const fs::path& p,const std::string& s){std::ofstream f(p,std::ios::binary|std::ios::trunc);f<<s;assert(f.good());}
std::string text(const fs::path& p){std::ifstream f(p,std::ios::binary);return {std::istreambuf_iterator<char>(f),std::istreambuf_iterator<char>()};}
std::string args(size_t i,double v){return std::to_string(i)+' '+(v<0?"1":"0")+' '+std::to_string(static_cast<unsigned long long>(std::llround(std::abs(v)*1000000)));}
struct Harness {
    pdaSettings::Bridge bridge;action_bindings::Sample sample{};fs::path root;ULONGLONG now=1000;unsigned seq=1,id=1;int page=12;bool focus=true,open=true;
    Harness(){root=fs::current_path()/L"aircraft-headless";assert(!fs::exists(root));fs::create_directory(root);weatherMenu::root=root;osd::root=root;weatherMenu::objectLimitPath=root/L"Engine.ini";
        weatherMenu::pending=0;weatherMenu::commands.clear();weatherMenu::nextCommandAttempt=0;weatherMenu::statusText.clear();controllers::available.clear();
        put(root/L"aircraft-profile.txt",aircraftProfile::serialize(aircraftProfile::defaults()));tick();}
    void tick(bool heartbeat=true){now+=60;if(heartbeat){++seq;put(root/L"pda-settings-owner.txt","1 "+std::to_string(session)+' '+std::to_string(seq)+' '+std::to_string(epoch)+' '+std::to_string(open)+' '+std::to_string(page)+" 0 "+std::to_string(seq));}
        bridge.pump(root,sample,focus,now,epoch);assert(!weatherMenu::window.load()&&!osd::editor.load()&&!weatherMenu::visible());}
    bool command(size_t index,double value){++id;put(root/L"pda-settings-request.txt","1 "+std::to_string(session)+' '+std::to_string(id)+' '+std::to_string(epoch)+' '+std::to_string(page)+" aircraftfield "+args(index,value)+' '+std::to_string(id));tick();
        std::istringstream in(text(root/L"pda-settings-state.txt"));std::array<std::string,21> h{};for(auto& v:h)assert(in>>v);return h[4]==std::to_string(id)&&h[5]=="1";}
};
void parser(){
    unsigned count=0;
    for(size_t i=0;i<aircraftProfile::count;++i){const auto section=pdaSettings::aircraftSection(i);if(section<0)continue;++count;pdaSettings::Request r;
        const auto request="1 12 3 1700000000000 "+std::to_string(section)+" aircraftfield "+args(i,aircraftProfile::fields[i].initial)+" 3";
        assert(pdaSettings::parseRequest(request,r)&&r.section==section&&r.args[0]==i);
        for(const auto wrong:{1,9,10,section==11?12:11}){auto invalid=request;const auto start=invalid.find(' ',20);(void)start;
            invalid="1 12 3 1700000000000 "+std::to_string(wrong)+" aircraftfield "+args(i,aircraftProfile::fields[i].initial)+" 3";assert(!pdaSettings::parseRequest(invalid,r));}
    }
    assert(count==75);pdaSettings::Owner owner;
    for(unsigned page=11;page<=14;++page)assert(pdaSettings::parseOwner("1 12 3 1700000000000 1 "+std::to_string(page)+" 0 3",owner));
    pdaSettings::Request r;
    for(const auto invalid:{"1 12 3 1700000000000 12 aircraftfield 0 0 0 3","1 12 3 1700000000000 12 aircraftfield 26 1 0 3",
        "1 12 3 1700000000000 12 aircraftfield 26 2 1 3","1 12 3 1700000000000 12 aircraftfield 26 0 9007199254740992 3",
        "1 12 3 1700000000000 12 aircraftfield 26 0 1 4 3","1 12 3 1700000000000 12 aircraftfield 26 -1 1 3"})assert(!pdaSettings::parseRequest(invalid,r));
    std::cout<<"PASS 75 schema fields exact domains/arity/signed micro precision; old owner IDs1/9/10 plus11..14; preset/journal/overflow rejected\n";
}
void persistence(){
    Harness h;auto p=aircraftProfile::defaults();aircraftProfile::set(p,"physics.bodyMassKg",.3751612903225807);
    aircraftProfile::set(p,"journal.maxSamples",321);put(h.root/L"aircraft-profile.txt",aircraftProfile::serialize(p));
    const auto journal=aircraftProfile::get(p,"journal.maxSamples");
    assert(h.command(aircraftProfile::index("physics.batteryPosition.x"),-.234567));aircraftProfile::Profile saved{};
    assert(aircraftProfile::parse(text(h.root/L"aircraft-profile.txt"),saved));assert(aircraftProfile::get(saved,"physics.batteryPosition.x")==-.234567);
    assert(aircraftProfile::get(saved,"physics.bodyMassKg")==.3751612903225807&&aircraftProfile::get(saved,"journal.maxSamples")==journal);
    const auto persisted=text(h.root/L"aircraft-profile.txt");const auto oldChoice=aircraftProfile::choiceText(3,persisted);put(h.root/L"aircraft-preset.txt",oldChoice);
    assert(h.command(aircraftProfile::index("physics.cameraPosition.x"),-.123456));
    assert(aircraftProfile::parse(text(h.root/L"aircraft-profile.txt"),saved)&&aircraftProfile::get(saved,"physics.bodyMassKg")==.48);
    assert(aircraftProfile::get(saved,"physics.cameraPosition.x")==-.123456&&aircraftProfile::get(saved,"presetId")==0);
    assert(text(h.root/L"aircraft-preset.txt")==oldChoice&&aircraftProfile::chosenPreset(oldChoice,text(h.root/L"aircraft-profile.txt"),true,true)==0);
    auto before=text(h.root/L"aircraft-profile.txt");h.page=11;
    assert(!h.command(aircraftProfile::index("physics.cameraPosition.x"),.2)&&text(h.root/L"aircraft-profile.txt")==before);
    h.page=14;assert(!h.command(aircraftProfile::index("link.controlDropEvery"),1)&&text(h.root/L"aircraft-profile.txt")==before);
    h.page=11;assert(h.command(aircraftProfile::index("rates.roll.superRate"),150));before=text(h.root/L"aircraft-profile.txt");
    assert(!h.command(aircraftProfile::index("rates.model"),2)&&text(h.root/L"aircraft-profile.txt")==before);
    h.page=12;const auto locked=CreateFileW((h.root/L"aircraft-profile.txt").c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);assert(locked!=INVALID_HANDLE_VALUE);
    assert(!h.command(aircraftProfile::index("physics.cameraPosition.x"),.25)&&text(h.root/L"aircraft-profile.txt")==before);CloseHandle(locked);
    h.focus=false;assert(!h.command(aircraftProfile::index("physics.cameraPosition.x"),.25)&&text(h.root/L"aircraft-profile.txt")==before);h.focus=true;
    h.now+=751;h.tick(false);assert(!h.bridge.eligible());h.tick();
    put(h.root/L"aircraft-profile.txt","ZoneFPVAircraft 1\ninvalid=1\n");assert(!h.command(aircraftProfile::index("physics.cameraPosition.x"),.25));
    assert(text(h.root/L"aircraft-profile.txt")=="ZoneFPVAircraft 1\ninvalid=1\n");
    fs::remove(h.root/L"aircraft-profile.txt");fs::remove(h.root/L"aircraft-preset.txt");put(h.root/L"flight-settings.txt","1.234567 37\n");put(h.root/L"battery-settings.txt","1 1 1850 4\n");
    assert(h.command(aircraftProfile::index("physics.enabled"),1));assert(aircraftProfile::parse(text(h.root/L"aircraft-profile.txt"),saved));
    assert(aircraftProfile::get(saved,"speed_preset")==1.234567&&aircraftProfile::get(saved,"camera_tilt")==37&&aircraftProfile::get(saved,"battery.capacity")==1850&&aircraftProfile::get(saved,"battery.cells")==4);
    unsigned applied=0;
    for(size_t i=0;i<aircraftProfile::count;++i){const auto page=pdaSettings::aircraftSection(i);if(page<0)continue;
        h.page=page;assert(h.command(i,aircraftProfile::fields[i].initial));
        assert(aircraftProfile::parse(text(h.root/L"aircraft-profile.txt"),saved));
        assert(std::abs(saved[i]-std::round(aircraftProfile::fields[i].initial*1000000)/1000000)<1e-12);++applied;
    }
    assert(applied==75);
    assert(!fs::exists(h.root/L"calibration-0.lua"));
    std::cout<<"PASS actual Bridge75 committed fields, negative fractional save, untouched17digit sibling/journal, materialized savedpreset, single atomicfile/choice preservation, whole-rate rejection, locked-file/focus/lease/corrupt-file, legacy basic-pref initialization; zero HWND\n";
}
}
int main(){parser();persistence();std::cout<<"PASS PDA aircraft scalar transport/persistence\n";}
