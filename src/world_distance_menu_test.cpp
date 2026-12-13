#define wmain bridgeMain
#include "input.cpp"
#undef wmain
#include <cassert>
#include <cstdlib>
namespace {
std::wstring text(HWND h){wchar_t value[2048]{};GetWindowTextW(h,value,2048);return value;}
RECT child(HWND h){RECT rect{};assert(GetWindowRect(h,&rect));MapWindowPoints(nullptr,weatherMenu::window.load(),reinterpret_cast<POINT*>(&rect),2);return rect;}
void write(const std::string& packet){std::ofstream file(weatherMenu::root/L"world-distance-status.txt");file<<packet;file.close();weatherMenu::refreshDistanceStatus(true);}
void screenshot(const fs::path& destination){
    const auto h=weatherMenu::window.load();RECT bounds{};assert(GetWindowRect(h,&bounds));const int width=bounds.right-bounds.left,height=bounds.bottom-bounds.top;
    // Print only our own test HWND offscreen, without activating it. Actual
    // Win32 edit/combo text requires this first visible-parent layout pass.
    SetWindowPos(h,nullptr,-20000,-20000,width,height,SWP_NOZORDER|SWP_NOACTIVATE|SWP_SHOWWINDOW);
    const auto dc=GetDC(h),memory=CreateCompatibleDC(dc);const auto bitmap=CreateCompatibleBitmap(dc,width,height);const auto previous=SelectObject(memory,bitmap);
    SendMessageW(h,WM_PRINT,reinterpret_cast<WPARAM>(memory),PRF_NONCLIENT|PRF_CLIENT|PRF_CHILDREN|PRF_ERASEBKGND);SelectObject(memory,previous);
    BITMAPINFO info{};info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);info.bmiHeader.biWidth=width;info.bmiHeader.biHeight=-height;info.bmiHeader.biPlanes=1;info.bmiHeader.biBitCount=32;info.bmiHeader.biCompression=BI_RGB;
    std::vector<unsigned char> pixels(static_cast<size_t>(width)*height*4);assert(GetDIBits(memory,bitmap,0,height,pixels.data(),&info,DIB_RGB_COLORS));
    BITMAPFILEHEADER header{};header.bfType=0x4d42;header.bfOffBits=sizeof(header)+sizeof(info.bmiHeader);header.bfSize=header.bfOffBits+static_cast<DWORD>(pixels.size());
    std::ofstream out(destination,std::ios::binary);out.write(reinterpret_cast<const char*>(&header),sizeof(header));out.write(reinterpret_cast<const char*>(&info.bmiHeader),sizeof(info.bmiHeader));out.write(reinterpret_cast<const char*>(pixels.data()),static_cast<std::streamsize>(pixels.size()));assert(out.good());
    DeleteObject(bitmap);DeleteDC(memory);ReleaseDC(h,dc);ShowWindow(h,SW_HIDE);SetWindowPos(h,nullptr,bounds.left,bounds.top,width,height,SWP_NOZORDER|SWP_NOACTIVATE);
}
}
int main(){
    _set_error_mode(_OUT_TO_STDERR);
    const auto foreground=GetForegroundWindow();
    const auto fixture=fs::temp_directory_path()/(L"ZoneFPV-distance-menu-"+std::to_wstring(GetCurrentProcessId()));
    assert(fs::create_directory(fixture));weatherMenu::root=fixture;weatherMenu::create();const auto h=weatherMenu::window.load();
    assert(h&&!IsWindowVisible(h));weatherMenu::selectPage(4);weatherMenu::setSliderValue(weatherMenu::distanceBox,6);
    const auto pending=weatherMenu::pending;const auto queued=weatherMenu::commands.size();const auto footer=text(weatherMenu::status);
    write("ZFPVWD2 7 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 7\n");
    assert(text(weatherMenu::distanceStatus).find(L"Выбрано: 10×")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Загруженные объекты: 5×")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Детальная геометрия: 1×")!=std::wstring::npos);
    assert(text(weatherMenu::distanceStatus).find(L"Детальная геометрия:")<text(weatherMenu::distanceStatus).find(L"Загруженные объекты:"));
    assert(text(weatherMenu::distanceStatus).find(L"10/10")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"временно ограничено")!=std::wstring::npos);
    write("ZFPVWD2 8 1 6 3 3 3 10 0 1 0 6 1 5000 1 0 8\n");
    assert(text(weatherMenu::distanceStatus).find(L"Детальная геометрия: 2×")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"3/10")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Загруженные объекты: 5×")!=std::wstring::npos);
    write("ZFPVWD2 9 1 6 0 0 4 10 1 1 1 0 1 1000 2 0 9\n");assert(text(weatherMenu::distanceStatus).find(L"Возвращается исходная")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Загруженные объекты: 1× (ограничено)")!=std::wstring::npos);
    write("ZFPVWD3 10 1 6 6 6 11 11 0 0 0 6 1 5000 1 0 1 2857 1 1 1 10\n");
    assert(text(weatherMenu::distanceStatus).find(L"Детальная геометрия: 10× · 11/11")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Ближние деревья: 2.857× (предел)")!=std::wstring::npos);
    write("ZFPVWD3 11 1 6 6 6 10 10 1 1 0 6 1 5000 1 0 1 2857 1 1 2 11\n");
    assert(text(weatherMenu::distanceStatus).find(L"Дальние деревья: нет данных")!=std::wstring::npos);
    write("ZFPVWD4 12 1 6 6 6 12 12 0 0 0 6 1 5000 1 0 1 5000 1 0 2 1 5000 1 0 12\n");
    assert(text(weatherMenu::distanceStatus).find(L"Ближние деревья: 5×")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Дальние деревья: 5×")!=std::wstring::npos);
    write("ZFPVWD4 14 1 6 6 6 13 13 0 0 0 6 1 10000 1 0 1 10000 1 0 1 1 10000 1 0 14\n");
    assert(text(weatherMenu::distanceStatus).find(L"Ближние деревья: 10×")!=std::wstring::npos&&text(weatherMenu::distanceStatus).find(L"Дальние деревья: 10×")!=std::wstring::npos);
    assert(text(weatherMenu::distanceStatus).find(L"Загруженные объекты: 10×")!=std::wstring::npos);
    write("ZFPVWD4 15 1 6 3 3 12 12 1 0 0 3 1 5000 1 0 1 2000 2 0 2 1 2000 2 0 15\n");
    assert(text(weatherMenu::distanceStatus).find(L"Дальние деревья: 2× (ограничено)")!=std::wstring::npos);
    // Unacknowledged selected thumb is not presented as applied by an old packet.
    weatherMenu::setSliderValue(weatherMenu::distanceBox,0);weatherMenu::refreshDistanceStatus(true);
    assert(text(weatherMenu::distanceStatus).find(L"Ожидается применение")!=std::wstring::npos);weatherMenu::setSliderValue(weatherMenu::distanceBox,6);
    write("ZFPVWD2 1 0 6 0 0 0 10 0 0 0 6 0 0 0 0 1\n");assert(text(weatherMenu::distanceStatus).find(L"во время FPV")!=std::wstring::npos);
    write("broken");assert(text(weatherMenu::distanceStatus).find(L"Нет свежих данных")!=std::wstring::npos);
    write("ZFPVWD2 2 1 6 0 0 10 10 1 1 0 0 1 5000 1 0 2\n");
    fs::last_write_time(fixture/L"world-distance-status.txt",fs::file_time_type::clock::now()-std::chrono::seconds(3));weatherMenu::refreshDistanceStatus(true);
    assert(text(weatherMenu::distanceStatus).find(L"Нет свежих данных")!=std::wstring::npos);
    assert(text(weatherMenu::status)==footer);
    std::uint64_t sequence=10;
    for(const auto size:{SIZE{560,560},SIZE{700,700},SIZE{1000,900}}){
        assert(SetWindowPos(h,nullptr,0,0,size.cx,size.cy,SWP_NOMOVE|SWP_NOZORDER|SWP_NOACTIVATE));
        for(int lang=0;lang<5;++lang){language::current=lang;language::relabel(h);const auto localizedFooter=text(weatherMenu::status);
            const auto seq=std::to_string(++sequence);write("ZFPVWD5 "+seq+" 1 6 4 4 12 12 1 1 0 6 1 5000 1 0 1 2857 1 1 2 1 3000 2 0 1 "+seq+"\n");
            const auto label=child(weatherMenu::distanceStatus),bottom=child(weatherMenu::status),slider=child(weatherMenu::distanceBox);
            assert(label.top>=slider.bottom&&label.bottom<=bottom.top);RECT needed{0,0,label.right-label.left,0};
            const auto dc=GetDC(weatherMenu::distanceStatus);const auto previous=SelectObject(dc,reinterpret_cast<HFONT>(SendMessageW(weatherMenu::distanceStatus,WM_GETFONT,0,0)));
            const auto caption=text(weatherMenu::distanceStatus);DrawTextW(dc,caption.c_str(),-1,&needed,DT_WORDBREAK|DT_CALCRECT|DT_NOPREFIX);
            SelectObject(dc,previous);ReleaseDC(weatherMenu::distanceStatus,dc);assert(needed.bottom<=label.bottom-label.top);assert(text(weatherMenu::status)==localizedFooter);
            assert(caption.find(language::tr(L"Не хватает свободных мест для объектов мира."))!=std::wstring::npos);
            if(lang==0&&(size.cx==560||size.cx==700))screenshot(fs::current_path()/("world-distance-"+std::to_string(size.cx)+".bmp"));
            weatherMenu::selectPage(10);
            const auto god=child(weatherMenu::worldOptions[2]);
            assert(child(weatherMenu::objectLimitStatus).bottom<god.top&&god.bottom<bottom.top);
            for(const auto& item:weatherMenu::pageControls)if(item.second==10&&item.first!=weatherMenu::soundProfileBox&&item.first!=weatherMenu::languageBox)
                assert(child(item.first).bottom<=bottom.top);
            weatherMenu::setStatus(L"Неуязвимость персонажа включена.");
            assert(text(weatherMenu::status)==language::tr(L"Неуязвимость персонажа включена."));
            if(lang==0&&size.cx==560)screenshot(fs::current_path()/"settings-invulnerability-560.bmp");
            weatherMenu::selectPage(4);
        }
    }
    language::current=0;
    assert(weatherMenu::sliderValue(weatherMenu::distanceBox)==6&&weatherMenu::pending==pending&&weatherMenu::commands.size()==queued);
    assert(!IsWindowVisible(h)&&GetForegroundWindow()==foreground);
    weatherMenu::cleanup();assert(fs::equivalent(fixture.parent_path(),fs::temp_directory_path())&&fixture.filename().wstring().find(L"ZoneFPV-distance-menu-")==0);fs::remove_all(fixture);
    std::cout<<"PASS hidden World and General widgets: distinct verified distances, object-slot reason, localized invulnerability status and layout in five languages at 560/700/1000\n";
}
