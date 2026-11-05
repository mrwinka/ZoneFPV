#pragma once
// Included inside weatherMenu after the shared native transport/control helpers.
inline aircraftProfile::Profile aircraftDraft=aircraftProfile::defaults();
inline bool aircraftDirty=false,aircraftSyncing=false;
inline int aircraftChoice=0;
inline HWND ratesModel=nullptr,rateFields[3][4]{},ratesGraph=nullptr,assemblyPreset=nullptr;
inline HWND aircraftField=nullptr,aircraftValue=nullptr,aircraftBounds=nullptr,aircraftSummary=nullptr;
inline HWND experimentField=nullptr,experimentValue=nullptr,experimentBounds=nullptr,experimentToggles[3]{};
inline HWND rateField=nullptr,rateValue=nullptr,rateBounds=nullptr,linkField=nullptr,linkValue=nullptr,linkBounds=nullptr;
inline bool ratesExpanded=false,linkTestsExpanded=false;
inline std::vector<HWND> ratesDetailControls;
inline const char* rateAxes[]={"roll","pitch","yaw"};
inline const char* rateKeys[]={"rcRate","superRate","expo","limit"};
inline std::wstring wide(const std::string& text){return std::wstring(text.begin(),text.end());}
inline std::string editText(HWND handle,size_t limit){const auto length=GetWindowTextLengthW(handle);if(length<0||static_cast<size_t>(length)>limit)return {};std::wstring text(static_cast<size_t>(length)+1,L'\0');GetWindowTextW(handle,text.data(),length+1);text.resize(static_cast<size_t>(length));std::string result;for(const auto c:text){if(c>127)return {};result+=static_cast<char>(c);}return result;}
inline void aircraftSummaryRefresh(){
    const wchar_t* names[]={L"пользовательская",L"3 inch",L"5 inch",L"7 inch"};
    const auto inertia=aircraftProfile::massInertia(aircraftDraft);std::wostringstream text;
    text<<(aircraftDirty?L"Черновик, не применён: ":L"Сохранённый выбор: ")<<names[aircraftChoice]<<L"; динамика "<<(aircraftProfile::get(aircraftDraft,"physics.enabled")==1?L"ВКЛ":L"ВЫКЛ")<<L"\n";
    text<<std::fixed<<std::setprecision(3)<<L"Масса "<<inertia[0]<<L" kg; инерция Ixx / Iyy / Izz:\n"<<std::setprecision(6)<<inertia[1]<<L" / "<<inertia[2]<<L" / "<<inertia[3]<<L" kg m²";
    SetWindowTextW(aircraftSummary,text.str().c_str());if(ratesGraph)InvalidateRect(ratesGraph,nullptr,TRUE);
}
inline std::array<HWND,3> aircraftEditor(int scope){
    if(scope==1)return {experimentField,experimentValue,experimentBounds};
    if(scope==2)return {rateField,rateValue,rateBounds};
    if(scope==3)return {linkField,linkValue,linkBounds};
    return {aircraftField,aircraftValue,aircraftBounds};
}
inline void aircraftFieldRefreshScope(int scope){
    const auto controls=aircraftEditor(scope);const auto selected=SendMessageW(controls[0],CB_GETCURSEL,0,0);if(selected==CB_ERR)return;
    const auto i=static_cast<size_t>(SendMessageW(controls[0],CB_GETITEMDATA,selected,0));if(i>=aircraftProfile::count)return;
    SetWindowTextW(controls[1],wide(aircraftProfile::number(aircraftDraft[i])).c_str());
    const auto& field=aircraftProfile::fields[i];auto text=wide(std::string(field.caption)+"  ["+aircraftProfile::number(field.minimum)+" .. "+aircraftProfile::number(field.maximum)+"]");
    const std::string name=field.name;
    if(name.compare(0,18,"physics.bodySizeM.")==0||name=="physics.armLengthM"||name=="physics.propDiameterM")text+=L"\nГабариты: корпус, винты, аккумулятор и камера.";
    else if(name=="radius")text+=L"\nТолько при выключенной динамике.";
    SetWindowTextW(controls[2],text.c_str());
}
inline void aircraftFieldRefresh(bool experiment){aircraftFieldRefreshScope(experiment?1:0);}
inline bool aircraftControlVisible(HWND child){
    if(child==ratesGraph)return !ratesExpanded;
    if(std::find(ratesDetailControls.begin(),ratesDetailControls.end(),child)!=ratesDetailControls.end())return ratesExpanded;
    return true;
}
inline void aircraftPopulateFields(int scope){
    const auto box=aircraftEditor(scope)[0];const auto selected=SendMessageW(box,CB_GETCURSEL,0,0);
    const auto previous=selected==CB_ERR?aircraftProfile::count:static_cast<size_t>(SendMessageW(box,CB_GETITEMDATA,selected,0));
    SendMessageW(box,CB_RESETCONTENT,0,0);LRESULT choice=0;
    for(size_t i=0;i<aircraftProfile::count;++i){const auto& field=aircraftProfile::fields[i];const std::string name=field.name;
        bool include=false;
        if(scope==0)include=field.section==1&&name!="presetId"&&name!="physics.enabled";
        else if(scope==1)include=name.compare(0,5,"wind.")==0&&name!="wind.enabled";
        else if(scope==2)include=field.section==0;
        else include=name.compare(0,5,"link.")==0&&name!="link.enabled"&&(linkTestsExpanded||name.find("Drop")==std::string::npos);
        if(!include)continue;
        const auto row=SendMessageW(box,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(wide(field.caption).c_str()));SendMessageW(box,CB_SETITEMDATA,row,static_cast<LPARAM>(i));if(i==previous)choice=row;
    }
    SendMessageW(box,CB_SETCURSEL,choice,0);aircraftFieldRefreshScope(scope);
}
inline void aircraftSync(){
    aircraftSyncing=true;SendMessageW(ratesModel,CB_SETCURSEL,static_cast<WPARAM>(aircraftProfile::get(aircraftDraft,"rates.model")),0);
    for(int a=0;a<3;++a)for(int f=0;f<4;++f){const auto value=aircraftProfile::get(aircraftDraft,std::string("rates.")+rateAxes[a]+'.'+rateKeys[f]);SetWindowTextW(rateFields[a][f],wide(aircraftProfile::number(value)).c_str());EnableWindow(rateFields[a][f],aircraftProfile::get(aircraftDraft,"rates.model")!=0);}
    const char* toggles[]={"physics.enabled","wind.enabled","link.enabled"};for(int i=0;i<3;++i)SendMessageW(experimentToggles[i],BM_SETCHECK,aircraftProfile::get(aircraftDraft,toggles[i])==1?BST_CHECKED:BST_UNCHECKED,0);
    SendMessageW(assemblyPreset,CB_SETCURSEL,static_cast<WPARAM>(aircraftChoice),0);
    for(int scope=0;scope<4;++scope)aircraftFieldRefreshScope(scope);aircraftSummaryRefresh();aircraftSyncing=false;
}
inline bool aircraftReadRates(){
    auto candidate=aircraftDraft;const auto model=SendMessageW(ratesModel,CB_GETCURSEL,0,0);if(model<0||model>2)return false;aircraftProfile::set(candidate,"rates.model",static_cast<double>(model));
    for(int a=0;a<3;++a)for(int f=0;f<4;++f){double value=0;if(!aircraftProfile::decimal(editText(rateFields[a][f],8),value))return false;aircraftProfile::set(candidate,std::string("rates.")+rateAxes[a]+'.'+rateKeys[f],value);}
    if(!aircraftProfile::validate(candidate)){setStatus(L"Rates: проверьте целые значения и пределы выбранной модели.");return false;}aircraftDraft=candidate;aircraftChoice=0;aircraftDirty=true;aircraftSummaryRefresh();return true;
}
inline bool aircraftSetFieldScope(int scope){
    const auto controls=aircraftEditor(scope);const auto selected=SendMessageW(controls[0],CB_GETCURSEL,0,0);if(selected==CB_ERR)return false;
    const auto i=static_cast<size_t>(SendMessageW(controls[0],CB_GETITEMDATA,selected,0));double value=0;
    if(i>=aircraftProfile::count||!aircraftProfile::decimal(editText(controls[1],24),value)){setStatus(L"Введите конечное число через точку, без единиц измерения.");return false;}
    auto candidate=aircraftDraft;candidate[i]=value;aircraftProfile::set(candidate,"presetId",0);
    if(!aircraftProfile::validate(candidate)){setStatus(L"Значение вне диапазона. Батарея: шаг 50 mAh; выпадение связи: 0 или не меньше 2 s.");return false;}
    aircraftDraft=candidate;aircraftChoice=0;aircraftDirty=true;aircraftSync();setStatus(L"Значение в черновике. Сохраните профиль для применения.");return true;
}
inline bool aircraftSetField(bool experiment){return aircraftSetFieldScope(experiment?1:0);}
inline bool aircraftReadFile(const fs::path& path,size_t cap,std::string& text){
    std::ifstream file(path,std::ios::binary);if(!file)return false;text.assign(cap+1,'\0');file.read(text.data(),static_cast<std::streamsize>(cap+1));const auto size=file.gcount();if(size<0||static_cast<size_t>(size)>cap||file.bad())return false;text.resize(static_cast<size_t>(size));return true;
}
// PDA scalar edits use committed files, never the desktop editor's draft or
// HWND controls. A changed custom-file stamp retires the old preset selection;
// the existing aircraftreload handler applies the complete validated profile.
inline bool aircraftReadCommitted(aircraftProfile::Profile& base){
    std::error_code error;const bool exists=fs::exists(root/L"aircraft-profile.txt",error);if(error)return false;
    std::string text,choice;base=aircraftProfile::defaults();
    if(exists&&(!aircraftReadFile(root/L"aircraft-profile.txt",16384,text)||!aircraftProfile::parse(text,base)))return false;
    const auto readOptional=[&](const wchar_t* name,size_t cap,std::string& data,bool& present){std::error_code fileError;present=fs::exists(root/name,fileError);return !fileError&&(!present||aircraftReadFile(root/name,cap,data));};
    bool present=false;if(!readOptional(L"aircraft-preset.txt",32,choice,present))return false;
    const auto selected=aircraftProfile::chosenPreset(choice,text,true,exists);
    if(selected>0)base=aircraftProfile::preset(selected);
    else if(!exists){
        // Match normal startup when no complete profile has been saved yet.
        std::string flightText;
        if(!readOptional(L"flight-settings.txt",64,flightText,present))return false;
        if(present){
            std::istringstream input(flightText);double speedValue=0;int tiltValue=0;std::string extra;
            if(!(input>>speedValue>>tiltValue)||input>>extra||!std::isfinite(speedValue)||speedValue<0||speedValue>5||tiltValue<0||tiltValue>60)return false;
            aircraftProfile::set(base,"speed_preset",std::max(1.,speedValue));aircraftProfile::set(base,"camera_tilt",tiltValue);
        }
        std::string packText;
        if(!readOptional(L"battery-settings.txt",128,packText,present))return false;
        if(present){
            std::istringstream input(packText);BatterySettings pack;if(!parseBatterySettings(input,pack))return false;
            aircraftProfile::set(base,"battery.enabled",pack.enabled?1:0);aircraftProfile::set(base,"battery.capacity",pack.capacity);aircraftProfile::set(base,"battery.cells",pack.cells);
        }
    }
    return aircraftProfile::validate(base);
}
inline bool aircraftApplyHeadlessField(size_t index,double value){
    if(index>=aircraftProfile::count||!std::isfinite(value))return false;
    const auto& field=aircraftProfile::fields[index];const std::string name=field.name;
    if(name=="presetId"||name.compare(0,8,"journal.")==0)return false;
    auto base=aircraftProfile::defaults();if(!aircraftReadCommitted(base))return false;
    if(name=="rates.model"){
        if(value!=std::floor(value)||value<0||value>2)return false;
        if(aircraftProfile::get(base,"rates.model")==value)return true;
        if(!aircraftProfile::changeRateModel(base,static_cast<int>(value)))return false;
    }else base[index]=value;
    aircraftProfile::set(base,"presetId",0);
    if(!aircraftProfile::validate(base))return false;
    const auto serialized=aircraftProfile::serialize(base);
    if(serialized.empty()||!savePreference(L"aircraft-profile.txt",serialized))return false;
    send("aircraftreload 1");return true;
}
inline std::string aircraftRatesText(const aircraftProfile::Profile& profile){
    if(!aircraftProfile::validate(profile))return {};
    std::string text="ZoneFPVRates 1\n";
    for(size_t i=0;i<aircraftProfile::count;++i)if(aircraftProfile::fields[i].section==0)
        text+=std::string(aircraftProfile::fields[i].name)+'='+aircraftProfile::number(profile[i])+'\n';
    return text;
}
inline bool aircraftParseRatesText(const std::string& text,const aircraftProfile::Profile& base,aircraftProfile::Profile& result){
    if(text.empty()||text.size()>32768||text.find('\0')!=std::string::npos)return false;
    auto next=base;
    if(text.rfind("ZoneFPVRates ",0)==0){
        std::istringstream input(text);std::string line;std::getline(input,line);if(!line.empty()&&line.back()=='\r')line.pop_back();
        if(line!="ZoneFPVRates 1")return false;std::set<size_t> seen;
        while(std::getline(input,line)){
            if(!line.empty()&&line.back()=='\r')line.pop_back();if(line.empty())continue;if(line.size()>256)return false;
            const auto equals=line.find('=');if(equals==std::string::npos)return false;
            const auto index=aircraftProfile::index(line.substr(0,equals));double value=0;
            if(index>=aircraftProfile::count||aircraftProfile::fields[index].section!=0||!seen.insert(index).second||!aircraftProfile::decimal(line.substr(equals+1),value))return false;
            next[index]=value;
        }
        for(size_t i=0;i<aircraftProfile::count;++i)if(aircraftProfile::fields[i].section==0&&!seen.count(i))return false;
    }else{
        int assigned=0,ignored=0;std::string reason;
        if(!aircraftProfile::importCLI(text,base,next,assigned,ignored,reason))return false;
    }
    aircraftProfile::set(next,"presetId",0);if(!aircraftProfile::validate(next))return false;result=next;return true;
}
inline bool aircraftTransferRatesHeadless(bool importing){
    auto current=aircraftProfile::defaults();if(!aircraftReadCommitted(current)){setStatus(L"Сохранённый профиль недоступен; рейты не изменены.");return false;}
    if(!importing){
        const auto text=aircraftRatesText(current);if(text.empty()||!savePreference(L"rates-export.txt",text))return false;
        const auto message=L"Экспорт рейтов: "+(root/L"rates-export.txt").wstring();setStatus(message.c_str());return true;
    }
    std::string text;aircraftProfile::Profile next{};
    if(!aircraftReadFile(root/L"rates-import.txt",32768,text)||!aircraftParseRatesText(text,current,next)){
        setStatus(L"Импорт отклонён. Проверьте rates-import.txt: ZoneFPVRates или один CLI rateprofile Betaflight.");return false;
    }
    if(!savePreference(L"aircraft-profile.txt",aircraftProfile::serialize(next)))return false;
    send("aircraftreload 1");setStatus(L"Рейты импортированы; остальные параметры сборки сохранены.");return true;
}
inline void aircraftBasicControls(const aircraftProfile::Profile& p){
    setSliderValue(speed,aircraftProfile::get(p,"speed_preset"));setSliderValue(tilt,aircraftProfile::get(p,"camera_tilt"));setSliderValue(batteryCapacity,aircraftProfile::get(p,"battery.capacity"));setSliderValue(batteryCells,aircraftProfile::get(p,"battery.cells"));SendMessageW(batteryEnabled,BM_SETCHECK,aircraftProfile::get(p,"battery.enabled")==1?BST_CHECKED:BST_UNCHECKED,0);
}
inline bool synchronizeAircraftCommand(const std::string& command){
    const bool flight=command.compare(0,7,"flight ")==0,pack=command.compare(0,8,"battery ")==0;if(!flight&&!pack)return true;
    std::error_code error;const auto exists=fs::exists(root/L"aircraft-profile.txt",error);
    const auto hasChoice=!exists&&!error&&fs::exists(root/L"aircraft-preset.txt",error);if(!exists&&!hasChoice&&!error)return true;
    // A named build can differ completely from the preserved custom file.
    // An explicit basic edit starts from the effective committed build, just
    // like a PDA aircraft-field edit, and becomes a custom complete profile.
    aircraftProfile::Profile committed{};const auto valid=!error&&aircraftReadCommitted(committed);
    auto next=committed;bool parsed=false;std::istringstream input(command);std::string kind,extra;input>>kind;
    if(flight){double multiplier=0,angle=0;if((input>>multiplier>>angle)&&!(input>>extra)){aircraftProfile::set(next,"speed_preset",multiplier);aircraftProfile::set(next,"camera_tilt",angle);parsed=true;}}
    else {int on=0,capacity=0,cells=0;if((input>>on>>capacity>>cells)&&!(input>>extra)){aircraftProfile::set(next,"battery.enabled",on);aircraftProfile::set(next,"battery.capacity",capacity);aircraftProfile::set(next,"battery.cells",cells);parsed=true;}}
    aircraftProfile::set(next,"presetId",0);
    if(!valid||!parsed||!aircraftProfile::validate(next)||!savePreference(L"aircraft-profile.txt",aircraftProfile::serialize(next))){
        if(valid)aircraftBasicControls(committed);else {for(const auto handle:{speed,tilt,batteryCapacity,batteryCells})if(const auto item=sliderSetting(handle))setSliderValue(handle,item->committed);BatterySettings prior;std::ifstream file(root/L"battery-settings.txt");parseBatterySettings(file,prior);SendMessageW(batteryEnabled,BM_SETCHECK,prior.enabled?BST_CHECKED:BST_UNCHECKED,0);}
        setStatus(L"Не удалось обновить полный профиль. Изменение не отправлено.");return false;
    }
    if(flight){for(const auto key:{"speed_preset","camera_tilt"})aircraftProfile::set(aircraftDraft,key,aircraftProfile::get(next,key));}
    else {for(const auto key:{"battery.enabled","battery.capacity","battery.cells"})aircraftProfile::set(aircraftDraft,key,aircraftProfile::get(next,key));}
    aircraftChoice=0;aircraftProfile::set(aircraftDraft,"presetId",0);
    aircraftBasicControls(next);aircraftSync();return true;
}
inline bool aircraftSave(){
    if(!aircraftReadRates())return false;
    const auto text=aircraftProfile::serialize(aircraftDraft);if(text.empty()||!savePreference(L"aircraft-profile.txt",text)){setStatus(L"Не удалось сохранить профиль. Прежний файл сохранён.");return false;}
    aircraftDirty=false;aircraftChoice=0;aircraftBasicControls(aircraftDraft);aircraftSync();send("aircraftreload 1");return true;
}
inline bool aircraftImportText(const std::string& text,bool cli){
    aircraftProfile::Profile parsed{};int assigned=0,ignored=0;std::string reason;
    const auto ok=cli?aircraftProfile::importCLI(text,aircraftDraft,parsed,assigned,ignored,reason):aircraftProfile::parse(text,parsed);
    if(!ok){setStatus(L"Импорт отклонён: неполный профиль, неподдерживаемая модель или неверные параметры.");return false;}
    aircraftDraft=parsed;aircraftChoice=0;aircraftDirty=true;aircraftSync();
    if(cli){const auto message=L"CLI: принято "+std::to_wstring(assigned)+L", пропущено "+std::to_wstring(ignored)+L" строк. Проверьте кривую и сохраните.";setStatus(message.c_str());}
    else setStatus(L"Профиль загружен в черновик. Проверьте и сохраните для применения.");return true;
}
inline void aircraftReloadDraft(){
    std::string text;aircraftProfile::Profile parsed{};if(aircraftReadFile(root/L"aircraft-profile.txt",16384,text)&&aircraftProfile::parse(text,parsed)){aircraftDraft=parsed;aircraftChoice=0;aircraftDirty=true;aircraftSync();setStatus(L"Пользовательский профиль в черновике. Сохраните для применения.");}
    else setStatus(L"Сохранённый профиль отсутствует или повреждён. Черновик сохранён.");
}
inline bool aircraftChooseFile(bool save,fs::path& path){
    wchar_t name[32768]=L"aircraft-profile.txt";OPENFILENAMEW dialog{};dialog.lStructSize=sizeof(dialog);dialog.hwndOwner=window.load();dialog.lpstrFilter=L"Text profiles (*.txt)\0*.txt\0All files\0*.*\0";dialog.lpstrFile=name;dialog.nMaxFile=32768;dialog.lpstrDefExt=L"txt";
    dialog.Flags=OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(save?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);
    if(!(save?GetSaveFileNameW(&dialog):GetOpenFileNameW(&dialog)))return false;path=name;return true;
}
inline void aircraftImportFile(bool cli){fs::path path;if(!aircraftChooseFile(false,path))return;std::string text;if(!aircraftReadFile(path,cli?32768:16384,text)){setStatus(L"Файл недоступен или слишком велик.");return;}aircraftImportText(text,cli);}
inline void aircraftExportFile(){
    if(!aircraftReadRates())return;fs::path path;if(!aircraftChooseFile(true,path))return;
    const auto temporary=fs::path(path.wstring()+L".zonefpv.tmp");std::ofstream file(temporary,std::ios::binary|std::ios::trunc);file<<aircraftProfile::serialize(aircraftDraft);file.close();
    if(!file||!MoveFileExW(temporary.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING))setStatus(L"Не удалось экспортировать профиль.");else setStatus(L"Полный профиль экспортирован. В игру изменения не применены.");
}
inline void refreshAircraftPreferences(){
    if(aircraftDirty)return;
    std::string text,choice;aircraftProfile::Profile loaded{};std::error_code error;
    const auto exists=fs::exists(root/L"aircraft-profile.txt",error);
    const auto valid=aircraftReadFile(root/L"aircraft-profile.txt",16384,text)&&aircraftProfile::parse(text,loaded);
    aircraftReadFile(root/L"aircraft-preset.txt",32,choice);
    aircraftChoice=aircraftProfile::chosenPreset(choice,text,valid||(!exists&&!error),exists);
    if(aircraftChoice>0)loaded=aircraftProfile::preset(aircraftChoice);
    if(valid||aircraftChoice>0)aircraftBasicControls(loaded);
    if(valid||aircraftChoice>0)aircraftDraft=loaded;
    else {aircraftDraft=aircraftProfile::defaults();aircraftProfile::set(aircraftDraft,"speed_preset",sliderValue(speed));aircraftProfile::set(aircraftDraft,"camera_tilt",sliderValue(tilt));aircraftProfile::set(aircraftDraft,"battery.enabled",SendMessageW(batteryEnabled,BM_GETCHECK,0,0)==BST_CHECKED?1:0);aircraftProfile::set(aircraftDraft,"battery.capacity",sliderValue(batteryCapacity));aircraftProfile::set(aircraftDraft,"battery.cells",sliderValue(batteryCells));}
    aircraftSync();
}
inline bool aircraftSelectPreset(int preset){
    if(preset<0||preset>3)return false;
    std::string text;aircraftProfile::Profile custom{};std::error_code error;
    const auto exists=fs::exists(root/L"aircraft-profile.txt",error);
    const auto valid=aircraftReadFile(root/L"aircraft-profile.txt",16384,text)&&aircraftProfile::parse(text,custom);
    if(error||(exists&&!valid)||(!exists&&preset==0)){
        aircraftSync();setStatus(L"Пользовательский профиль отсутствует или повреждён. Выбор не отправлен.");return false;
    }
    if(!savePreference(L"aircraft-preset.txt",aircraftProfile::choiceText(preset,text,exists))){
        aircraftSync();setStatus(L"Не удалось сохранить выбор сборки. Изменение не отправлено.");return false;
    }
    aircraftChoice=preset;aircraftDraft=preset?aircraftProfile::preset(preset):custom;
    aircraftDirty=false;aircraftBasicControls(aircraftDraft);aircraftSync();send("aircraftpresetcurrent 1");
    setStatus(exists?L"Выбор сохранён. Запрос применения поставлен в очередь.":L"Сборка сохранена; запрос в очереди. Пользовательский файл не создавался.");return true;
}
inline LRESULT CALLBACK ratesGraphProc(HWND h,UINT message,WPARAM wp,LPARAM lp){
    if(message!=WM_PAINT&&message!=WM_PRINTCLIENT)return DefWindowProcW(h,message,wp,lp);
    const bool printing=message==WM_PRINTCLIENT;PAINTSTRUCT paint{};const auto dc=printing?reinterpret_cast<HDC>(wp):BeginPaint(h,&paint);RECT r{};GetClientRect(h,&r);FillRect(dc,&r,uiTheme::brush());SetBkMode(dc,TRANSPARENT);SetTextColor(dc,uiTheme::foreground());const auto graphFont=SendMessageW(h,WM_GETFONT,0,0);const auto oldFont=SelectObject(dc,graphFont?reinterpret_cast<HGDIOBJ>(graphFont):GetStockObject(DEFAULT_GUI_FONT));
    const int left=40,top=18,right=r.right-12,bottom=r.bottom-24;double maximum=1;
    for(const auto axis:rateAxes)maximum=std::max(maximum,std::abs(aircraftProfile::degrees(aircraftDraft,axis,1)));
    maximum=std::ceil(maximum/100)*100;const auto grid=CreatePen(PS_SOLID,1,uiTheme::dark?RGB(80,80,80):RGB(190,190,190));const auto old=SelectObject(dc,grid);
    for(int i=0;i<=4;++i){const auto y=bottom-(bottom-top)*i/4;MoveToEx(dc,left,y,nullptr);LineTo(dc,right,y);}MoveToEx(dc,left,top,nullptr);LineTo(dc,left,bottom);SelectObject(dc,old);DeleteObject(grid);
    const COLORREF colors[]={RGB(235,150,30),RGB(60,170,220),RGB(205,90,170)};
    for(int a=0;a<3;++a){const auto pen=CreatePen(PS_SOLID,2,colors[a]);const auto previous=SelectObject(dc,pen);for(int i=0;i<=100;++i){const auto x=left+(right-left)*i/100,y=bottom-static_cast<int>((bottom-top)*aircraftProfile::degrees(aircraftDraft,rateAxes[a],i/100.)/maximum);if(!i)MoveToEx(dc,x,y,nullptr);else LineTo(dc,x,y);}SelectObject(dc,previous);DeleteObject(pen);SetTextColor(dc,colors[a]);const auto label=wide(rateAxes[a]);TextOutW(dc,left+a*85,0,label.c_str(),static_cast<int>(label.size()));}
    SetTextColor(dc,uiTheme::foreground());const auto maxLabel=std::to_wstring(static_cast<int>(maximum));TextOutW(dc,0,top,maxLabel.c_str(),static_cast<int>(maxLabel.size()));TextOutW(dc,left,bottom+6,L"0",1);SIZE stickLabel{};GetTextExtentPoint32W(dc,L"100% stick",10,&stickLabel);TextOutW(dc,right-stickLabel.cx,bottom+6,L"100% stick",10);SelectObject(dc,oldFont);if(!printing)EndPaint(h,&paint);return 0;
}
inline bool aircraftCommand(int id,int notification){
    if(id==629&&notification==CBN_SELCHANGE){aircraftSelectPreset(static_cast<int>(SendMessageW(assemblyPreset,CB_GETCURSEL,0,0)));return true;}
    if(id==600&&notification==CBN_SELCHANGE){const auto model=SendMessageW(ratesModel,CB_GETCURSEL,0,0);if(model==aircraftProfile::get(aircraftDraft,"rates.model"))return true;if(!aircraftProfile::changeRateModel(aircraftDraft,static_cast<int>(model)))return true;aircraftProfile::set(aircraftDraft,"presetId",0);aircraftChoice=0;aircraftDirty=true;aircraftSync();setStatus(L"Модель в черновике. Legacy сохраняет прежнюю кривую.");return true;}
    if((id==631||id==651||id==624||id==641)&&notification==CBN_SELCHANGE){aircraftFieldRefreshScope(id==631?0:id==651?1:id==624?2:3);return true;}
    if(notification!=BN_CLICKED)return false;
    if(id==623){ratesExpanded=!ratesExpanded;selectPage(11);return true;}
    if(id==644){linkTestsExpanded=SendMessageW(reinterpret_cast<HWND>(GetDlgItem(window,644)),BM_GETCHECK,0,0)==BST_CHECKED;aircraftPopulateFields(3);return true;}
    if(id==626||id==643)return aircraftSetFieldScope(id==626?2:3);
    if(id==620){aircraftReadRates();return true;}if(id==621||id==639||id==659||id==645){aircraftSave();return true;}if(id==622){aircraftImportFile(true);return true;}
    if(id==630)return aircraftCommand(629,CBN_SELCHANGE);
    if(id==633||id==653){aircraftSetField(id==653);return true;}if(id==635){aircraftReloadDraft();return true;}if(id==636){aircraftExportFile();return true;}if(id==637){aircraftImportFile(false);return true;}
    if(id>=660&&id<=662){const char* names[]={"physics.enabled","wind.enabled","link.enabled"};aircraftProfile::set(aircraftDraft,names[id-660],SendMessageW(experimentToggles[id-660],BM_GETCHECK,0,0)==BST_CHECKED?1:0);aircraftChoice=0;aircraftDirty=true;aircraftSync();setStatus(L"Переключатель в черновике. Сохраните для применения.");return true;}
    return false;
}
inline void createAircraftControls(){
    ratesDetailControls.clear();
    const auto label=[](const wchar_t* value,int y,int height=22){return control(L"STATIC",value,0,178,y,474,height);};
    const auto button=[](const wchar_t* value,int x,int y,int width,int id){return control(L"BUTTON",value,WS_TABSTOP,x,y,width,30,id);};
    const auto combo=[](int y,int id){return control(L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_VSCROLL|WS_TABSTOP,178,y,474,230,id);};
    buildingPage=11;ratesModel=combo(104,600);for(const auto value:{L"Legacy — прежнее управление",L"Actual — Betaflight 4.5.2",L"Betaflight — RC rate / super rate"})SendMessageW(ratesModel,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(value));
    label(L"Actual: центр / максимум ×10 deg/s; BF: RC / Super ÷100.",140);
    const wchar_t* titles[]={L"RC / Center",L"Super / Max",L"Expo %",L"Limit deg/s"};for(int f=0;f<4;++f)control(L"STATIC",titles[f],0,230+f*105,171,100,22);
    for(int a=0;a<3;++a){control(L"STATIC",wide(rateAxes[a]).c_str(),0,178,199+a*34,50,24);for(int f=0;f<4;++f){rateFields[a][f]=control(L"EDIT",L"",ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,230+f*105,196+a*34,98,26,601+a*4+f);SendMessageW(rateFields[a][f],EM_SETLIMITTEXT,8,0);}}
    button(L"График / все параметры rates",178,301,474,623);
    WNDCLASSW cls{};cls.lpfnWndProc=ratesGraphProc;cls.hInstance=GetModuleHandleW(nullptr);cls.lpszClassName=L"ZoneFPVRatesGraph";RegisterClassW(&cls);ratesGraph=control(cls.lpszClassName,L"",WS_BORDER,178,341,474,131,619);
    const auto rateFirst=pageControls.size();rateField=combo(341,624);rateValue=control(L"EDIT",L"",ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,178,382,225,28,625);SendMessageW(rateValue,EM_SETLIMITTEXT,24,0);button(L"Изменить в черновике",418,381,234,626);rateBounds=label(L"",422,46);
    for(size_t i=rateFirst;i<pageControls.size();++i)ratesDetailControls.push_back(pageControls[i].first);
    button(L"Обновить график",178,482,228,620);button(L"Сохранить и применить",418,482,234,621);button(L"Импорт rates из CLI .txt",178,524,474,622);
    buildingPage=12;assemblyPreset=combo(104,629);for(const auto value:{L"Пользовательская сборка из файла",L"3 inch cinewhoop, 350 g",L"5 inch freestyle, 650 g",L"7 inch long range, 920 g"})SendMessageW(assemblyPreset,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(value));button(L"Применить выбранную сборку",178,143,474,630);
    experimentToggles[0]=control(L"BUTTON",L"Динамика сборки / масса / инерция",BS_AUTOCHECKBOX|WS_TABSTOP,178,184,474,30,660);
    label(L"Все параметры сборки",230);aircraftField=combo(258,631);aircraftValue=control(L"EDIT",L"",ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,178,297,225,28,632);SendMessageW(aircraftValue,EM_SETLIMITTEXT,24,0);button(L"Изменить в черновике",418,296,234,633);aircraftBounds=label(L"",337,48);aircraftSummary=label(L"",397,68);
    button(L"Загрузить сохранённый",178,482,228,635);button(L"Сохранить и применить",418,482,234,639);button(L"Импорт профиля .txt",178,524,228,637);button(L"Экспорт .txt",418,524,234,636);
    buildingPage=13;experimentToggles[1]=control(L"BUTTON",L"Ветер и порывы",BS_AUTOCHECKBOX|WS_TABSTOP,178,104,474,30,661);
    label(L"Параметр ветра",158);experimentField=combo(186,651);experimentValue=control(L"EDIT",L"",ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,178,229,225,28,652);SendMessageW(experimentValue,EM_SETLIMITTEXT,24,0);button(L"Изменить в черновике",418,228,234,653);experimentBounds=label(L"",277,60);
    label(L"Скорость и вертикальный поток — м/с.\nНаправление — градусы; период порывов — секунды.\nВетер можно использовать с любой моделью динамики.",372,84);button(L"Сохранить и применить",178,524,474,659);
    buildingPage=14;experimentToggles[2]=control(L"BUTTON",L"Раздельные каналы управления и видео",BS_AUTOCHECKBOX|WS_TABSTOP,178,104,474,30,662);
    label(L"Параметр канала",158);linkField=combo(186,641);linkValue=control(L"EDIT",L"",ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,178,229,225,28,642);SendMessageW(linkValue,EM_SETLIMITTEXT,24,0);button(L"Изменить в черновике",418,228,234,643);linkBounds=label(L"",277,60);
    control(L"BUTTON",L"Показать настройки проверки потери сигнала",BS_AUTOCHECKBOX|WS_TABSTOP,178,359,474,42,644);
    label(L"Множители дальности управления и видео задаются отдельно.\nПроверки потери сигнала выключены при интервале 0.\nИзменения сохраняются полным профилем.",422,74);button(L"Сохранить и применить",178,524,474,645);
    for(int scope=0;scope<4;++scope)aircraftPopulateFields(scope);aircraftSync();
}
