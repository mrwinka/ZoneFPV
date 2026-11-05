#define wmain privateInputEntryNotCalled
#include "input.cpp"
#undef wmain
#include <cassert>
namespace {
void put(const fs::path& p,const std::string& s){std::ofstream f(p,std::ios::binary);f<<s;assert(f.good());}
std::string read(const fs::path& p){std::ifstream f(p,std::ios::binary);return {std::istreambuf_iterator<char>(f),{}};}
void rateRoundtrip(){
    for(int model=0;model<3;++model){
        auto profile=aircraftProfile::defaults();aircraftProfile::set(profile,"rates.model",model);
        aircraftProfile::set(profile,"roll_rate",371.125);aircraftProfile::set(profile,"expo",.234567);
        aircraftProfile::set(profile,"rates.roll.rcRate",model==2?100:30);
        aircraftProfile::set(profile,"rates.roll.superRate",model==2?72:85);
        auto base=aircraftProfile::defaults();aircraftProfile::set(base,"physics.bodyMassKg",.4123456789);
        const auto encoded=weatherMenu::aircraftRatesText(profile);assert(encoded.rfind("ZoneFPVRates 1\n",0)==0);
        aircraftProfile::Profile result{};assert(weatherMenu::aircraftParseRatesText(encoded,base,result));
        int count=0;for(size_t i=0;i<aircraftProfile::count;++i){if(aircraftProfile::fields[i].section==0){assert(result[i]==profile[i]);++count;}
            else if(std::string(aircraftProfile::fields[i].name)!="presetId")assert(result[i]==base[i]);}
        assert(count==18);
        assert(!weatherMenu::aircraftParseRatesText(encoded+"physics.bodyMassKg=1\n",base,result));
        assert(!weatherMenu::aircraftParseRatesText(encoded+"expo=.2\n",base,result));
        assert(!weatherMenu::aircraftParseRatesText("ZoneFPVRates 1\nrates.model=1\n",base,result));
    }
    auto base=aircraftProfile::defaults();aircraftProfile::Profile result{};
    assert(weatherMenu::aircraftParseRatesText("set rates_type = ACTUAL\nset roll_rc_rate = 30\nset roll_srate = 90\n",base,result));
    assert(aircraftProfile::get(result,"rates.model")==1&&aircraftProfile::get(result,"rates.roll.rcRate")==30);
    assert(!weatherMenu::aircraftParseRatesText("rateprofile 0\nset rates_type = ACTUAL\nrateprofile 1\n",base,result));
    std::cout<<"PASS all18 rate fields/three models exact roundtrip, unrelated assembly preservation, strict corrupt/duplicate/multiple-profile rejection\n";
}
struct Harness{
    pdaSettings::Bridge bridge;action_bindings::Sample sample{};fs::path root;
    unsigned seq=0,id=0;ULONGLONG now=1000;int page=11;bool focus=true;
    const pdaSettings::Integer epoch=1700000000000ULL,session=1700000000012ULL;
    Harness(){root=fs::current_path()/L"pda-ui-fixture";assert(!fs::exists(root));fs::create_directory(root);
        weatherMenu::root=osd::root=root;weatherMenu::objectLimitPath=root/L"Engine.ini";
        weatherMenu::pending=0;weatherMenu::commands.clear();weatherMenu::nextCommandAttempt=0;
        put(root/L"aircraft-profile.txt",aircraftProfile::serialize(aircraftProfile::defaults()));tick();}
    void tick(){now+=60;++seq;put(root/L"pda-settings-owner.txt","1 "+std::to_string(session)+' '+std::to_string(seq)+' '+std::to_string(epoch)+" 1 "+std::to_string(page)+" 0 "+std::to_string(seq));bridge.pump(root,sample,focus,now,epoch);
        assert(!weatherMenu::window.load()&&!osd::editor.load());}
    bool command(const std::string& action){++id;put(root/L"pda-settings-request.txt","1 "+std::to_string(session)+' '+std::to_string(id)+' '+std::to_string(epoch)+' '+std::to_string(page)+' '+action+" 0 "+std::to_string(id));tick();
        std::istringstream in(read(root/L"pda-settings-state.txt"));std::array<std::string,21> h{};for(auto& v:h)assert(in>>v);return h[4]==std::to_string(id)&&h[5]=="1";}
};
void bridgeAndPalette(){
    Harness h;auto profile=aircraftProfile::defaults();aircraftProfile::set(profile,"physics.bodyMassKg",.4123456789);
    put(h.root/L"aircraft-profile.txt",aircraftProfile::serialize(profile));weatherMenu::aircraftDraft=aircraftProfile::preset(3);
    assert(h.command("ratesexport"));auto exported=read(h.root/L"rates-export.txt");aircraftProfile::Profile exportedProfile{};
    assert(weatherMenu::aircraftParseRatesText(exported,profile,exportedProfile));
    for(size_t i=0;i<aircraftProfile::count;++i)if(aircraftProfile::fields[i].section==0)assert(exportedProfile[i]==profile[i]);
    auto next=profile;aircraftProfile::set(next,"rates.model",1);aircraftProfile::set(next,"rates.roll.rcRate",31);
    put(h.root/L"rates-import.txt",weatherMenu::aircraftRatesText(next));assert(h.command("ratesimport"));
    aircraftProfile::Profile saved{};assert(aircraftProfile::parse(read(h.root/L"aircraft-profile.txt"),saved));
    assert(aircraftProfile::get(saved,"rates.roll.rcRate")==31&&aircraftProfile::get(saved,"physics.bodyMassKg")==.4123456789);
    const auto before=read(h.root/L"aircraft-profile.txt");put(h.root/L"rates-import.txt","invalid profile\n");assert(!h.command("ratesimport")&&read(h.root/L"aircraft-profile.txt")==before);
    h.page=12;put(h.root/L"rates-import.txt",exported);assert(!h.command("ratesimport")&&read(h.root/L"aircraft-profile.txt")==before);
    h.page=11;h.focus=false;assert(!h.command("ratesimport")&&read(h.root/L"aircraft-profile.txt")==before);
    h.focus=true;put(h.root/L"rates-import.txt",exported);
    const auto lock=CreateFileW((h.root/L"aircraft-profile.txt").c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);assert(lock!=INVALID_HANDLE_VALUE);
    assert(!h.command("ratesimport")&&read(h.root/L"aircraft-profile.txt")==before);CloseHandle(lock);
    osd::items=osd::defaults;osd::items[0].color=11;osd::save();assert(read(h.root/L"osd-layout.txt").rfind("9 ",0)==0&&osd::load()&&osd::items[0].color==11);
    auto corrupt=read(h.root/L"osd-layout.txt");corrupt[0]='8';put(h.root/L"osd-layout.txt",corrupt);assert(!osd::load()&&osd::items[0].color==11);
    std::cout<<"PASS actual headless owned rates ACK/files, wrong section/focus/corruption/locked-file no overwrite, no HWND, palette9/old8 strict compatibility\n";
}
void pointerPacket(){
    navigationKeys::State state;state.sample(false,false,false,true);state.sample(true,false,false,true);assert(state.mouseSequence==0);
    state.sample(true,false,false,false);state.sample(true,false,false,true);assert(state.mouseSequence==1);
    const auto dir=fs::current_path()/L"pointer-fixture";assert(!fs::exists(dir));fs::create_directory(dir);
    assert(navigationKeys::publish(dir,state,true,false,false,true));std::istringstream input(read(dir/L"pda-navigation.txt"));
    unsigned version=0,focus=0,q=0,e=0,mouse=0;ULONGLONG seq=0,qSeq=0,eSeq=0,mSeq=0,tail=0;long long epoch=0;std::string extra;
    assert(input>>version>>seq>>epoch>>focus>>q>>e>>qSeq>>eSeq>>mouse>>mSeq>>tail);assert(!(input>>extra));
    assert(version==2&&seq==tail&&epoch>0&&focus==1&&mouse==1&&mSeq==1);
    std::cout<<"PASS pointerv2 actual atomic publication, held-focus baseline and foreground press-sequence\n";
    for(int id=1;id<=3;++id)put(dir/(L"ready-"+std::to_wstring(id)+L".txt"),aircraftProfile::serialize(aircraftProfile::preset(id)));
    assert(osd::resizeItemSize(24,{10,10},{40,30},{0,0,100,30})>24);
    assert(osd::resizeItemSize(24,{10,10},{-300,-300},{0,0,100,30})==14);
}
}
int main(){rateRoundtrip();bridgeAndPalette();pointerPacket();}
