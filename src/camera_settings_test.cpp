#define wmain bridgeMain
#include "input.cpp"
#undef wmain
#include <cassert>
#include <cstdlib>

int main(){
    _set_error_mode(_OUT_TO_STDERR);std::cout<<std::unitbuf;
    const auto fixture=fs::temp_directory_path()/(L"ZoneFPV-camera-settings-"+std::to_wstring(GetCurrentProcessId()));
    fs::create_directories(fixture);weatherMenu::root=fixture;weatherMenu::create();
    const auto h=weatherMenu::window.load();assert(h&&!IsWindowVisible(h));
    // A delayed ACK must never create a degree-by-degree camera trajectory.
    weatherMenu::pending=1;
    weatherMenu::commands={"weather Clearly"};
    for(int angle=0;angle<=60;++angle)weatherMenu::send("flight 2.000000 "+std::to_string(angle));
    assert(weatherMenu::commands.size()==2&&weatherMenu::commands.front()=="weather Clearly"&&weatherMenu::commands.back()=="flight 2.000000 60");
    weatherMenu::send("weather Rainy");weatherMenu::send("flight 3.000000 12");weatherMenu::send("flight 4.000000 17");
    assert(weatherMenu::commands.size()==4&&weatherMenu::commands[1]=="flight 2.000000 60"&&weatherMenu::commands[2]=="weather Rainy"&&weatherMenu::commands[3]=="flight 4.000000 17");
    std::cout<<"PASS latest unsent angle/speed pair replaces old degrees without crossing non-flight barriers\n";
    weatherMenu::pending=0;weatherMenu::commands.clear();weatherMenu::setSliderValue(weatherMenu::tilt,5);
    RECT channel{};SendMessageW(weatherMenu::tilt,TBM_GETCHANNELRECT,0,reinterpret_cast<LPARAM>(&channel));
    SendMessageW(weatherMenu::tilt,WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(channel.right+3,(channel.top+channel.bottom)/2));
    assert(weatherMenu::sliderValue(weatherMenu::tilt)==60&&weatherMenu::commands.empty()&&weatherMenu::pending);
    std::ifstream in(fixture/L"environment.txt");ULONGLONG id=0;std::string verb,speed;int angle=0;
    assert(in>>id>>verb>>speed>>angle);assert(verb=="flight"&&angle==60);
    std::cout<<"PASS track click directly selects final60degrees with one command, no page-step animation\n";
    weatherMenu::pending=1;weatherMenu::commands.clear();
    for(int a=1;a<60;++a){SendMessageW(weatherMenu::tilt,TBM_SETPOS,TRUE,a);weatherMenu::moveSlider(weatherMenu::tilt,TB_THUMBTRACK);}
    assert(weatherMenu::commands.empty());weatherMenu::moveSlider(weatherMenu::tilt,TB_ENDTRACK);
    assert(weatherMenu::commands.size()==1&&weatherMenu::commands.back().find(" 59")!=std::string::npos);
    std::cout<<"PASS dragging previews locally and releases one final camera angle\n";
    assert(sizeof(weatherMenu::experimentToggles)/sizeof(HWND)==3&&!GetDlgItem(h,663));
    for(const auto box:{weatherMenu::aircraftField,weatherMenu::experimentField}){
        for(LRESULT row=0;row<SendMessageW(box,CB_GETCOUNT,0,0);++row){
            const auto field=static_cast<size_t>(SendMessageW(box,CB_GETITEMDATA,row,0));
            assert(field<aircraftProfile::count&&std::string(aircraftProfile::fields[field].name).compare(0,8,"journal.")!=0);
        }
    }
    auto p=aircraftProfile::defaults();aircraftProfile::set(p,"journal.enabled",1);aircraftProfile::Profile round{};
    assert(aircraftProfile::parse(aircraftProfile::serialize(p),round)&&aircraftProfile::get(round,"journal.enabled")==1);
    std::cout<<"PASS journal is absent from controls while existing profile files remain parseable\n";
    in.close();weatherMenu::cleanup();assert(fs::equivalent(fixture.parent_path(),fs::temp_directory_path())&&fixture.filename().wstring().find(L"ZoneFPV-camera-settings-")==0);fs::remove_all(fixture);
    return 0;
}
