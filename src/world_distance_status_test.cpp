#include "world_distance_status.h"
#include <cassert>
#include <iostream>
int main(){
    using namespace worldDistanceStatus;
    const std::string memory="ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 7\n";
    Snapshot snapshot{};assert(parse(memory,snapshot)&&snapshot.selected==6&&snapshot.effective==0&&snapshot.limited&&snapshot.grids==10&&snapshot.renderKnown&&snapshot.renderMilli==5000);
    const auto saved=snapshot.sequence;
    for(const auto& bad:std::initializer_list<std::string>{std::string{},std::string(193,' '),"ZFPVWD2 07 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 7\n",
        "ZFPVWD2 7 1 7 0 0 10 10 1 1 0 0 1 5000 1 0 7\n","ZFPVWD2 7 1 6 0 0 11 10 1 1 0 0 1 5000 1 0 7\n",
        "ZFPVWD2 7 1 6 0 0 10 9 1 1 0 0 1 5000 1 0 7\n","ZFPVWD2 7 1 6 0 0 10 10 9 1 0 0 1 5000 1 0 7\n",
        "ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 8\n","ZFPVWD2 0 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 0\n",
        "ZFPVWD2 7 0 6 0 0 10 10 0 0 0 0 0 0 0 0 7\n","ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 7 extra",
        "ZFPVWD2 7 1 6 nan 0 10 10 1 1 0 0 1 5000 1 0 7","ZFPVWD2 9007199254740992 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 9007199254740992",
        "ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 10001 1 0 7","ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 0 5000 1 0 7",
        "ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 4 0 7","ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 1 2 7",
        "ZFPVWD1 7 1 6 0 0 10 10 1 1 0 0 7"}){
        assert(!parse(bad,snapshot)&&snapshot.sequence==saved);
    }
    const std::string trees="ZFPVWD3 8 1 6 6 6 11 11 0 0 0 6 1 5000 1 0 1 2857 1 1 1 8";
    assert(parse(trees,snapshot)&&snapshot.total==11&&snapshot.grids==11&&snapshot.treeKnown&&snapshot.treeMilli==2857&&snapshot.treeClamped&&snapshot.treeGridState==1);
    for(const auto& bad:std::initializer_list<std::string>{
        "ZFPVWD3 8 1 6 6 6 11 11 0 0 0 6 1 5000 1 0 1 2857 1 1 0 8",
        "ZFPVWD3 8 1 6 6 6 10 10 0 0 0 6 1 5000 1 0 1 2857 1 1 1 8",
        "ZFPVWD3 8 1 6 6 6 11 11 0 0 0 6 1 5000 1 0 0 2857 1 1 1 8",
        "ZFPVWD3 8 1 6 6 6 11 11 0 0 0 6 1 5000 1 0 1 10001 1 1 1 8",
        "ZFPVWD3 8 1 6 6 6 10 10 0 0 0 6 1 5000 1 0 0 0 3 1 2 8",
        "ZFPVWD3 8 1 6 6 6 10 10 0 0 0 6 1 5000 1 0 1 1000 4 0 2 8",
        "ZFPVWD3 8 0 6 0 0 0 10 0 0 0 6 0 0 0 0 1 1000 1 0 0 8"
    })assert(!parse(bad,snapshot)&&snapshot.sequence==8);
    const std::string ten="ZFPVWD4 9 1 6 6 6 13 13 0 0 0 6 1 10000 1 0 1 10000 1 0 1 1 10000 1 0 9";
    assert(parse(ten,snapshot)&&snapshot.renderMilli==10000&&snapshot.treeMilli==10000&&snapshot.farMilli==10000);
    for(const auto field:{std::string("1 10000 1 0 1 10000"),std::string("1 10000 1 0 1 1"),std::string("1 10000 1 0 9")}){
        auto bad=ten;const auto pos=bad.find(field);assert(pos!=std::string::npos);bad.replace(pos,7,"1 10001");assert(!parse(bad,snapshot)&&snapshot.sequence==9);
    }
    Reader reader;assert(reader.accept(memory,true,1000)&&reader.available);assert(reader.accept(memory,true,3000));
    assert(!reader.accept(memory,true,3001)&&!reader.available); // Even if a stale writer touches the file.
    assert(reader.accept("ZFPVWD2 1 0 6 0 0 0 10 0 0 0 6 0 0 0 0 1",true,3002)&&!reader.value.active); // New game sequence reset.
    assert(!reader.accept(memory,false,3003)&&!reader.available);assert(!reader.accept("torn",true,3004));
    const auto fixture=std::filesystem::temp_directory_path()/("ZoneFPV-distance-parser-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    assert(std::filesystem::create_directory(fixture));const auto path=fixture/"world-distance-status.txt";
    {std::ofstream f(path);f<<memory;}reader={};assert(reader.read(path,10));
    std::filesystem::last_write_time(path,std::filesystem::file_time_type::clock::now()-std::chrono::seconds(3));assert(!reader.read(path,20));
    {std::ofstream f(path);f<<std::string(193,' ');}assert(!reader.read(path,30));
    std::filesystem::remove(path);assert(!reader.read(path,40));assert(std::filesystem::remove(fixture));
    std::cout<<"PASS bounded193 rejection, canonical tokens, duplicate receipt, scalar/flag/range limits, unchanged-output failure, inactive, fileage, sequence-stall and reset\n";
}
