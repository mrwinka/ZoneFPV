#define wmain bridgeMain
#include "input.cpp"
#undef wmain
#include <cassert>
int main(){
    navigationKeys::State state;
    state.sample(false,false,false);state.sample(true,true,false);
    assert(state.qSequence==0&&state.eSequence==0);
    state.sample(true,false,false);state.sample(true,true,false);
    state.sample(true,true,false);state.sample(true,false,false);
    assert(state.qSequence==1&&state.eSequence==0&&!state.qHeld);
    state.sample(true,false,true);state.sample(true,false,false);
    assert(state.eSequence==1&&!state.eHeld);
    state.sample(false,false,false);state.sample(true,true,true);
    assert(state.qSequence==1&&state.eSequence==1);
    state.sample(true,false,false);state.sample(true,true,false);
    assert(state.qSequence==2&&state.eSequence==1);
    navigationKeys::Wheel wheel;
    wheel.add(60);assert(!wheel.up);wheel.add(60);wheel.add(-240);
    assert(wheel.up==1&&wheel.down==2);
    const auto root=fs::temp_directory_path()/(L"ZoneFPV-navigation-test-"+std::to_wstring(GetCurrentProcessId()));
    fs::create_directories(root);
    assert(navigationKeys::publish(root,state,true,false,false));
    std::ifstream packet(root/L"pda-navigation.txt");
    int version=0,focus=0,q=0,e=0,mouse=0;ULONGLONG seq=0,qSeq=0,eSeq=0,mouseSeq=0,end=0;long long epoch=0;std::string extra;
    assert(packet>>version>>seq>>epoch>>focus>>q>>e>>qSeq>>eSeq>>mouse>>mouseSeq>>end);
    assert(!(packet>>extra));packet.close();
    assert(version==2&&mouse==0&&mouseSeq==0&&seq==state.sequence&&end==seq&&epoch>0&&focus==1&&q==0&&e==0&&qSeq==2&&eSeq==1);
    assert(navigationKeys::publish(root,state,true,false,false,true,&wheel));
    packet.open(root/L"pda-navigation.txt");ULONGLONG up=0,down=0;
    assert(packet>>version>>seq>>epoch>>focus>>q>>e>>qSeq>>eSeq>>mouse>>mouseSeq>>up>>down>>end);
    assert(version==3&&seq==end&&up==1&&down==2&&mouse==1);
    packet.close();
    assert(!fs::exists(root/L"pda-navigation.tmp"));
    assert(fs::remove(root/L"pda-navigation.txt")&&fs::remove(root));
    std::cout<<"PASS short PDA taps, held keys, focus return and atomic keyboard packet publication\n";
}
