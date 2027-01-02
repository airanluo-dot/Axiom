#include "pch.h"
#include "MainWindow.xaml.h"
#include "Formula.h"
#include "NumberInput.h"
#include "MainWindow.g.cpp"

namespace winrt::Axiom::implementation {
using studio::text;
using studio::number;
using studio::flag;
using studio::member;
using studio::diagnose;
using studio::displayNumber;
using Auto=ux::Automation::AutomationProperties;
using Key=Windows::System::VirtualKey;
using Mods=Windows::System::VirtualKeyModifiers;
using V=ux::Visibility;
using Toggle=ui::Primitives::ToggleButton;
using namespace std::chrono_literals;
namespace {
std::wstring wide(std::string const& input) { return std::wstring(to_hstring(input)); }
std::string utf8(std::wstring_view input) { return to_string(input); }
std::wstring value(Json const& j,char const* key) { return wide(text(j,key)); }
std::wstring decimal(double x,int digits=7) { return wide(displayNumber(x,digits)); }
std::wstring editable(double x) { return wide(studio::editNumber(x)); }
std::wstring coordinates(Json const& point) {
    return std::wstring(flag(point,"locationIsApproximate")?L"≈ (":L"(")+
        wide(text(point,"exactX",displayNumber(number(point,"x"))))+L", "+
        wide(text(point,"exactY",displayNumber(number(point,"y"))))+L")";
}
std::wstring feature(Json const& point) {
    auto kind=text(point,"kind");
    if (kind=="zero") return L"零点";
    if (kind=="verticalIntercept") return L"纵截距";
    if (kind=="intersection") return L"交点";
    if (kind=="localMinimum") return L"极小值";
    if (kind=="localMaximum") return L"极大值";
    if (kind=="stationaryInflection") return L"驻点拐点";
    return L"候选点";
}
ux::GridLength star(double weight=1) { return {weight,ux::GridUnitType::Star}; }
ux::GridLength px(double value) { return {value,ux::GridUnitType::Pixel}; }
ui::TextBlock written(std::wstring const& content,double size=14,bool strong=false) {
    ui::TextBlock label;
    label.Text(content); label.FontSize(size);
    if(strong) label.FontWeight({600});
    label.TextWrapping(ux::TextWrapping::Wrap);
    return label;
}
ux::Media::SolidColorBrush paint(uint32_t rgb) {
    return ux::Media::SolidColorBrush(Windows::UI::Color{255,static_cast<uint8_t>(rgb>>16),
        static_cast<uint8_t>(rgb>>8),static_cast<uint8_t>(rgb)});
}
void copy(std::wstring const& text) {
    Windows::ApplicationModel::DataTransfer::DataPackage data;
    data.SetText(text);
    Windows::ApplicationModel::DataTransfer::Clipboard::SetContent(data);
    Windows::ApplicationModel::DataTransfer::Clipboard::Flush();
}
std::wstring kindName(std::string const& kind) {
    if(kind=="plot2D") return L"二维图形";
    if(kind=="plot3D") return L"三维图形";
    if(kind=="geometry") return L"几何构造";
    if(kind=="note") return L"笔记";
    if(kind=="slider") return L"滑块";
    if(kind=="action") return L"动作";
    if(kind=="table") return L"数据表";
    if(kind=="image") return L"附件";
    return L"算式";
}
}

MainWindow::MainWindow() {
    InitializeComponent();
    ux::Window window=*this;
    check_hresult(window.as<IWindowNative>()->get_WindowHandle(&hwnd));
    SetWindowSubclass(hwnd,[](HWND host, UINT message, WPARAM wParam, LPARAM lParam, UINT_PTR, DWORD_PTR) -> LRESULT {
        if (message==WM_GETMINMAXINFO) {
            auto info=reinterpret_cast<MINMAXINFO*>(lParam);
            auto result=DefSubclassProc(host,message,wParam,lParam);
            auto dpi=GetDpiForWindow(host);
            info->ptMinTrackSize.x=MulDiv(392,dpi,96);
            info->ptMinTrackSize.y=MulDiv(525,dpi,96);
            return result;
        }
        return DefSubclassProc(host,message,wParam,lParam);
    },1,0);
    ExtendsContentIntoTitleBar(true);
    SetTitleBar(TitleDrag());
    auto icon=LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(101));
    SendMessageW(hwnd,WM_SETICON,ICON_BIG,reinterpret_cast<LPARAM>(icon));
    SendMessageW(hwnd,WM_SETICON,ICON_SMALL,reinterpret_cast<LPARAM>(icon));
    MONITORINFO mi{sizeof(mi)};
    GetMonitorInfoW(MonitorFromWindow(hwnd,MONITOR_DEFAULTTONEAREST),&mi);
    auto dpi=GetDpiForWindow(hwnd);
    int ww=mi.rcWork.right-mi.rcWork.left,wh=mi.rcWork.bottom-mi.rcWork.top;
    int w=std::min(ww-16,MulDiv(1260,dpi,96)),h=std::min(wh-12,MulDiv(830,dpi,96));
    SetWindowPos(hwnd,nullptr,mi.rcWork.left+(ww-w)/2,mi.rcWork.top+(wh-h)/2,w,h,SWP_NOZORDER|SWP_NOACTIVATE);
    Root().Loaded([this](auto&&,auto&&){ safe([this]{initialize();}); });
    AppWindow().Closing([this](auto&&,auto const& args){
        diagnose("Close requested, drafts="+std::to_string(drafting)+", edited="+std::to_string(flag(state(),"dirty"))+
                 ", pending="+std::to_string(outstanding));
        if (acceptingClose) return;
        auto attempt=++closeIntent;
        if(!preserveInk()) { args.Cancel(true); return; }
        closeInkRevision=inkSession.revisionGeneration();
        if(outstanding>0 || (engine && !engine->available())) {
            args.Cancel(true);
            if(MessageBoxW(hwnd,L"计算进程尚未完成或已停止。保留最近确认的文档和当前草稿为恢复副本，并取消操作后关闭？尚未收到确认的操作不会自动重放。",
                L"Axiom",MB_OKCANCEL|MB_ICONQUESTION|MB_DEFBUTTON2)!=IDOK) return;
            safe([&]{
                if(!cancelWork()) return;
                acceptingClose=true; args.Cancel(false);
            });
            return;
        }
        if(drafting || flag(state(),"dirty")) {
            int choice=MessageBoxW(hwnd,L"要保存对文档的更改吗？",L"Axiom",MB_YESNOCANCEL|MB_ICONQUESTION);
            if(choice!=IDNO) args.Cancel(true);
            if(choice==IDNO) preserveRecovery=false;
            if(choice==IDYES) DispatcherQueue().TryEnqueue([this,attempt]{
                if(closeIntent==attempt) safe([this]{save(false,true);});
            });
        }
    });
    Closed([this](auto&&,auto&&){
        active=false;
        if(!preserveRecovery) clearRecovery();
        if(recoveryTimer) recoveryTimer.Stop();
        if (previewTimer) previewTimer.Stop();
        if (playTimer) playTimer.Stop();
        if (resizeTimer) resizeTimer.Stop();
        engine.reset();
        diagnose("Window closed");
    });
}

Json const& MainWindow::state() const {
    static const Json blank=Json::object();
    return last?member(*last,"workspace"):blank;
}
Json const& MainWindow::selected() const {
    for(auto const& row:member(state(),"rows")) if(text(row,"id")==editing) return row;
    static const Json blank=Json::object();
    return blank;
}
float MainWindow::raster() {
    if (auto x=Root().XamlRoot()) return static_cast<float>(x.RasterizationScale());
    return GetDpiForWindow(hwnd)/96.f;
}
studio::Theme MainWindow::theme() { return studio::Theme::current(Root().ActualTheme()==ux::ElementTheme::Dark); }
void MainWindow::status(std::wstring const& message) {
    Status().Text(message); ui::ToolTipService::SetToolTip(Status(),box_value(hstring(message)));
}
void MainWindow::error(std::wstring const& message) {
    status(message);
    MessageBoxW(hwnd,message.c_str(),L"Axiom",MB_OK|MB_ICONWARNING);
}
void MainWindow::safe(std::function<void()> const& action) {
    try { action(); }
    catch (hresult_error const& e) { diagnose("XAML "+to_string(e.message())); error(std::wstring(e.message())); }
    catch (std::exception const& e) { diagnose(e.what()); error(wide(e.what())); }
}
void MainWindow::setTitle() {
    auto title=value(state(),"title");
    if(auto file=value(state(),"path"); !file.empty()) title=Path(file).filename().wstring();
    if(title.empty() || title==L"Untitled") title=L"未命名";
    if(drafting || flag(state(),"dirty")) title+=L"  •";
    Caption().Text(title); Title(title+L" — Axiom");
}

void MainWindow::initialize() {
    if(engine) return;
    diagnose("Window loaded");
    engine=std::make_unique<studio::Engine>(DispatcherQueue());
    resizeTimer=ux::DispatcherTimer(); resizeTimer.Interval(55ms);
    resizeTimer.Tick([this](auto&&,auto&&){
        resizeTimer.Stop();
        safe([this]{ display(); render(); });
    });
    Root().SizeChanged([this](auto&&,auto&&){layout();});
    Root().XamlRoot().Changed([this](auto&&,auto&&){ if(active) resizeTimer.Start(); });
    Root().ActualThemeChanged([this](auto&&,auto&&){ if(active) { titleColors(); resizeTimer.Start(); } });
    titleColors();
    Viewport().SizeChanged([this](auto&&,auto&&){ resizeTimer.Start(); });
    previewTimer=ux::DispatcherTimer(); previewTimer.Interval(185ms);
    previewTimer.Tick([this](auto&&,auto&&){ previewTimer.Stop(); safe([this]{refreshPreview();}); });
    playTimer=ux::DispatcherTimer(); playTimer.Interval(85ms);
    playTimer.Tick([this](auto&&,auto&&){ if(outstanding==0 && active) request({{"op","state"}},false); });
    controls(); menus(); keys(); gestures(); inkEvents(); storage(); layout();
    int argc=0;
    auto args=CommandLineToArgvW(GetCommandLineW(),&argc);
    std::wstring arg=argc>1?args[1]:L"", arg2=argc>2?args[2]:L"";
    LocalFree(args);
    if (arg==L"--new") launch();
    else if(arg==L"--example") example(arg2);
    else if(!arg.empty()) launch(Path(arg));
    else example(L"Intersections");
}
void MainWindow::request(Json intent,bool replaceEditor,std::function<void(Json const&)> done,std::function<void()> failed) {
    if(!active) return;
    auto op=text(intent,"op");
    if(!engine) {
        // A failed restart leaves no Engine instance. Complete the rejection
        // just like a transport failure so an Apply receipt cannot stay pending.
        if(failed) failed();
        if(op=="recognize") recognitionFinished(inkSession.requestGeneration());
        diagnose("Request rejected: engine unavailable; op="+op);
        std::wstring message=L"计算进程未启动，操作尚未提交。当前草稿已保留；请在“文件”中重启计算进程后重试。";
        if(op=="preview" || op=="state" || op=="checkpoint" || op=="orbitPreview") status(message);
        else error(message);
        return;
    }
    ++outstanding;
    if(!replaceEditor && !editing.empty()) intent["selectionID"]=editing;
    if(op!="preview" && op!="state" && op!="checkpoint" && op!="orbitPreview") Busy().Visibility(V::Visible);
    auto serial=editSerial;
    auto epoch=engineEpoch, document=documentEpoch, inkGeneration=inkSession.requestGeneration();
    engine->request(std::move(intent),[weak=get_weak(),serial,epoch,document,inkGeneration,replaceEditor,op,
        done=std::move(done),failed=std::move(failed)](studio::Reply reply) {
        auto self=weak.get();
        if(!self || !self->active || self->engineEpoch!=epoch) return;
        self->safe([&] {
            if(--self->outstanding==0) self->Busy().Visibility(V::Collapsed);
            if(op=="recognize") self->recognitionFinished(inkGeneration);
            if(self->documentEpoch!=document) return;
            if(!flag(*reply,"ok")) {
                if(failed) failed();
                auto message=value(member(*reply,"error"),"message");
                if(!self->engine->available()) {
                    if(!self->engineFaultReported) {
                        self->engineFaultReported=true;
                        if(self->retainRecovery()) self->status(message+L"  草稿已保留；可在“文件”中重启计算进程。");
                    }
                    return;
                }
                if(op=="preview") {
                    self->PreviewScroll().Visibility(V::Collapsed);
                    self->EditorHint().Text(message);
                    ui::ToolTipService::SetToolTip(self->EditorHint(),box_value(hstring(message)));
                } else if(op=="checkpoint") self->status(L"自动恢复暂时不可用 · "+message);
                else self->error(message);
                return;
            }
            if(op=="preview" && (self->editSerial!=serial || !self->drafting)) return;
            if(reply->contains("workspace")) {
                self->last=reply;
                if(reply->contains("document")) self->recoveryDocument=(*reply)["document"];
                if(op!="new" && op!="open" && op!="example" && op!="restore" && op!="recover" &&
                   !(replaceEditor && self->editSerial==serial) &&
                   self->drafting && !self->editing.empty() && self->selected().empty()) {
                    self->editing.clear(); ++self->editorEpoch; self->draftCommits.cancel();
                    self->initialSource.clear();
                    self->updateDraft();
                }
                self->load(self->state(),replaceEditor && self->editSerial==serial);
            }
            if(done) done(member(*reply,"result"));
        });
    });
}
void MainWindow::layout() {
    auto width=Root().ActualWidth(),height=Root().ActualHeight();
    if(width<1 || height<1) return;
    narrow=width<800;
    diagnose("Size "+std::to_string(int(width))+"x"+std::to_string(int(height)));
    Quick().Visibility(width>790?V::Visible:V::Collapsed);
    Mode().Visibility(width>610?V::Visible:V::Collapsed);
    Degrees().Visibility(width>555?V::Visible:V::Collapsed);
    Preferences().Visibility(width>500?V::Visible:V::Collapsed);
    RailScroll().Visibility(width<570?V::Collapsed:V::Visible);
    RailColumn().Width(px(width<570?0:52));
    SheetColumn().Width(narrow?star():px(std::clamp(width*.31,308.,410.)));
    GraphColumn().Width(narrow?px(0):star());
    ui::Grid::SetColumn(Board(),narrow?1:2);
    ui::Grid::SetRow(Sheet(),narrow?1:0);
    bool sideBySide=narrow && width>=530;
    bool compact=narrow && !sideBySide;
    ExtraRow().Height(narrow?star(1):px(0));
    MainRow().Height(narrow?star(1.12):star());
    Sheet().Visibility(V::Visible);
    EditorColumn().Width(sideBySide?star(1.12):px(0));
    ui::Grid::SetColumn(EditorPanel(),sideBySide?1:0);
    ui::Grid::SetRow(EditorPanel(),sideBySide?0:compact?1:2);
    ui::Grid::SetRowSpan(EditorPanel(),sideBySide?3:1);
    EditorPanel().BorderThickness(sideBySide?ux::Thickness{1,0,0,0}:ux::Thickness{0,1,0,0});
    EditorPanel().MaxHeight(narrow?1000.:std::max(200.,height-330.));
    EditorPanel().Visibility(!compact || compactEditor?V::Visible:V::Collapsed);
    Rows().Visibility(compact && compactEditor?V::Collapsed:V::Visible);
    CompactSwitch().Visibility(compact?V::Visible:V::Collapsed);
    CompactSwitch().Content(box_value(hstring(compactEditor?L"查看列表":L"编辑内容")));
    SheetTitle().Visibility(compact?V::Collapsed:V::Visible);
    FormScroll().Visibility(height<620 || (narrow && height<655)?V::Collapsed:V::Visible);
    if(narrow) PreviewScroll().Visibility(V::Collapsed);
    Coordinates().Visibility(width>580?V::Visible:V::Collapsed);
    resizeTimer.Start();
}
void MainWindow::load(Json const& data,bool replace) {
    updating=true;
    try {
        Undo().IsEnabled(flag(data,"canUndo")); Redo().IsEnabled(flag(data,"canRedo"));
        bool degree=text(member(data,"settings"),"angleMode")=="degrees";
        Degrees().IsChecked(degree); Degrees().Content(box_value(hstring(degree?L"DEG":L"RAD")));
        Mode().SelectedIndex(text(data,"mode")=="professional"?1:0);
        if (replace) {
            graph.focus.reset();
            editing=text(data,"selected");
            editor(selected());
        }
        setTitle(); scheduleRecovery();
        if(flag(data,"playing")) playTimer.Start(); else playTimer.Stop();
        display(); render();
        if(!member(data,"diagnostics").empty()) status(wide(data["diagnostics"][0].get<std::string>()));
        else status((flag(data,"dirty")?L"有未保存的更改   ·   ":L"")+
            std::to_wstring(member(data,"rows").size())+L" 项   ·   "+decimal(number(member(data,"settings"),"precision",15))+
            L" 位精度   ·   离线");
        diagnose("Presented "+std::to_string(member(data,"rows").size())+" rows, "+std::to_string(member(data,"layers").size())+" layers");
        updating=false;
    } catch (...) {updating=false; throw;}
}

void MainWindow::controls() {
    kinds={{"expression",L"算式"},{"plot2D",L"二维图形"},{"plot3D",L"三维曲面"},
        {"curve",L"空间曲线"},{"note",L"笔记"},{"table",L"数据表"},{"slider",L"滑块"},{"action",L"动作"}};
    for(auto const& pair:kinds) Kind().Items().Append(box_value(hstring(pair.second)));
    Kind().SelectedIndex(0);
    Kind().SelectionChanged([this](auto&&,auto&&){
        if(updating) return;
        updateDraft();
        int index=Kind().SelectedIndex();
        Source().AcceptsReturn(index==4 || index==5);
        Source().Focus(ux::FocusState::Programmatic);
    });
    Source().TextCompositionStarted([this](auto&&,auto&&){ime=true;});
    Source().TextCompositionEnded([this](auto&&,auto&&){ime=false; previewTimer.Start();});
    Source().TextChanged([this](auto&&,auto&&){
        if(updating) return;
        updateDraft();
        previewTimer.Stop();
        if(!ime && drafting) previewTimer.Start();
    });
    Source().KeyDown([this](auto&&,input::KeyRoutedEventArgs const& args){
        if(ime) return;
        if(args.Key()==Key::Tab && Kind().SelectedIndex()==5) {
            auto shift=Microsoft::UI::Input::InputKeyboardSource::GetKeyStateForCurrentThread(Key::Shift);
            if ((shift & Windows::UI::Core::CoreVirtualKeyStates::Down) == Windows::UI::Core::CoreVirtualKeyStates::None) {
                args.Handled(true);insert(L"\t",0);return;
            }
        }
        if(args.Key()!=Key::Enter || Source().AcceptsReturn()) return;
        args.Handled(true); safe([&]{ apply(); });
    });
    Rows().SelectionChanged([this](auto&&,auto&&){
        int n=Rows().SelectedIndex();
        if(updating || n<0 || n>=int(member(state(),"rows").size())) return;
        select(text(state()["rows"][n],"id"));
    });
    auto bind=[this](auto const& button,std::function<void()> fn) {
        button.Click([this,fn](auto&&,auto&&){ safe(fn); });
    };
    bind(CompactSwitch(),[this]{ compactEditor=!compactEditor; layout(); });
    bind(OpenFile(),[this]{open();});
    bind(SaveFile(),[this]{save();});
    bind(Undo(),[this]{history(false);});
    bind(Redo(),[this]{history(true);});
    bind(Apply(),[this]{apply();});
    bind(AddNext(),[this]{ if(drafting) apply(true); else add(kinds.at(std::max(Kind().SelectedIndex(),0)).first); });
    bind(FindBlock(),[this]{search();});
    bind(Preferences(),[this]{settings(false);});
    bind(Inspect(),[this]{
        if(page!=Page::Ink) details();
        else if(!imageBlock.empty()) recognize(false);
        else saveInk();
    });
    bind(ZoomIn(),[this]{zoom(graph.bounds.width/2,graph.bounds.height/2,.8);});
    bind(ZoomOut(),[this]{zoom(graph.bounds.width/2,graph.bounds.height/2,1.25);});
    bind(HomeView(),[this] {
        if(page==Page::Space) request({{"op","orbit"},{"reset",true}},false);
        else {
            double a=6*std::max(.7f,graph.bounds.width/std::max(1.f,graph.bounds.height));
            request({{"op","settings"},{"xMin",-a},{"xMax",a},{"yMin",-6},{"yMax",6}},false);
        }
    });
    bind(Export(),[this]{exportAs(L"png");});
    bind(Range(),[this]{settings(true);});
    bind(Degrees(),[this]{request({{"op","settings"},{"angleMode",Degrees().IsChecked().Value()?"degrees":"radians"}},false);});
    Mode().SelectionChanged([this](auto&&,auto&&){
        if(!updating) request({{"op","settings"},{"mode",Mode().SelectedIndex()==0?"learning":"professional"}},false);
    });
    auto rail=[this](Page target,wchar_t const* glyph,wchar_t const* title) {
        Toggle mode;
        mode.Style(ux::Application::Current().Resources().Lookup(box_value(L"RailButton")).as<ux::Style>());
        ui::StackPanel content;
        content.Spacing(4);
        ui::FontIcon icon; icon.Glyph(glyph); icon.FontSize(19);
        content.Children().Append(icon);
        auto label=written(title,11);
        label.HorizontalAlignment(ux::HorizontalAlignment::Center);
        content.Children().Append(label);
        mode.Content(content);
        Auto::SetName(mode,title);
        mode.Click([this,target](auto&&,auto&&){ safe([&]{show(target);}); });
        Rail().Children().Append(mode);
        modes.push_back(mode);
    };
    rail(Page::Calculate,L"\uE8EF",L"计算");
    rail(Page::Plane,L"\uE9D2",L"二维");
    rail(Page::Space,L"\uF158",L"三维");
    rail(Page::Geometry,L"\uEEA3",L"几何");
    rail(Page::Statistics,L"\uE9D9",L"统计");
    rail(Page::Ink,L"\uEDC6",L"识别");
    auto symbol=[this](wchar_t const* title,wchar_t const* fragment,int back,int count,wchar_t const* name) {
        ui::Button button;
        button.MinWidth(36); button.MinHeight(32); button.Padding({6,2,6,3});
        button.FontFamily(ux::Media::FontFamily(L"Cambria Math")); button.FontSize(17);
        button.Content(box_value(hstring(title)));
        Auto::SetName(button,name);
        ui::ToolTipService::SetToolTip(button,box_value(hstring(name)));
        button.Click([this,fragment,back,count](auto&&,auto&&){insert(fragment,back,count);});
        Symbols().Children().Append(button);
    };
    symbol(L"⁄",L"()/()",4,0,L"分数");
    symbol(L"√",L"sqrt()",1,0,L"平方根");
    symbol(L"x²",L"^2",0,0,L"平方");
    symbol(L"xⁿ",L"^()",1,0,L"指数");
    symbol(L"π",L"π",0,0,L"圆周率");
    symbol(L"[ ]",L"[]",1,0,L"列表");
    symbol(L"⋯",L"matrix([[1,0],[0,1]])",12,1,L"矩阵");
}
void MainWindow::insert(std::wstring const& fragment,int back,int count) {
    auto offset=Source().SelectionStart();
    std::wstring replacement=fragment;
    std::wstring chosen=std::wstring(Source().SelectedText());
    if (!chosen.empty() && (fragment==L"()/()" || fragment==L"sqrt()" || fragment==L"^2")) {
        replacement=fragment==L"()/()"?L"("+chosen+L")/()":fragment==L"sqrt()"?L"sqrt("+chosen+L")":L"("+chosen+L")^2";
        back=fragment==L"()/()"?1:0;
    }
    Source().SelectedText(replacement);
    Source().Focus(ux::FocusState::Programmatic);
    Source().Select(std::max(0,offset+int(replacement.size())-back),count);
}
void MainWindow::show(Page value) {
    page=value; graph.focus.reset(); graph.selectedNodes.clear(); graph.cameraPreview.reset();
    geometryOwner.clear();
    for(size_t i=0;i<modes.size();++i) modes[i].IsChecked(i==static_cast<size_t>(page));
    BoardTitle().Text(page==Page::Calculate?L"计算结果":page==Page::Space?L"三维图形":
        page==Page::Geometry?L"几何构造":page==Page::Statistics?L"统计图":page==Page::Ink?L"手写与图片":L"二维图形");
    bool calc=page==Page::Calculate;
    DetailScroll().Visibility(calc?V::Visible:V::Collapsed);
    PlotButtons().Visibility(calc || page==Page::Ink?V::Collapsed:V::Visible);
    InkButtons().Visibility(page==Page::Ink?V::Visible:V::Collapsed);
    if(page!=Page::Ink) {
        PicturePanel().Visibility(V::Collapsed);
        Inspect().Content(box_value(L"详情"));Inspect().IsEnabled(true);
    }
    CanvasImage().Visibility(calc?V::Collapsed:V::Visible);
    render();
}
void MainWindow::updateDraft() {
    // WinUI can deliver TextChanged after the assignment has returned. Track
    // an actual difference from the presented row, not the event itself.
    auto index=Kind().SelectedIndex();
    auto type=index>=0?kinds.at(index).first:initialKind;
    bool changed=type!=initialKind || std::wstring_view(Source().Text())!=initialSource;
    if(changed || drafting) ++editSerial;
    drafting=changed;
    if(!changed) PreviewScroll().Visibility(V::Collapsed);
    setTitle(); scheduleRecovery();
}
void MainWindow::editor(Json const& row) {
    drafting=false; ++editSerial; ++editorEpoch;
    draftCommits.cancel();
    previewTimer.Stop(); PreviewScroll().Visibility(V::Collapsed);
    auto kind=text(row,"kind",page==Page::Space?"plot3D":page==Page::Calculate?"expression":"plot2D");
    if(kind=="plot3D" && text(row,"plotKind")=="curve") kind="curve";
    initialKind=kind;
    bool locked=kind=="image" || kind=="geometry";
    int index=-1;
    for (int i=0;i<int(kinds.size());++i) if(kinds[i].first==kind) index=i;
    Kind().SelectedIndex(index); Kind().IsEnabled(!locked);
    Source().IsReadOnly(locked); Source().AcceptsReturn(kind=="note" || kind=="table");
    initialSource=locked?kindName(kind):value(row,"source");
    Source().Text(initialSource);
    initialSource=std::wstring(Source().Text());
    Source().PlaceholderText(kind=="table"?L"按 Tab 分列，首行是列名":kind=="slider"?L"变量名":kind=="plot3D"?L"z = sin(x) cos(y)":L"输入算式或公式");
    Apply().IsEnabled(!locked);
    Apply().Content(box_value(hstring(locked?L"只读":editing.empty()?L"添加":L"应用")));
    EditorHint().Text(locked?L"在画布中操作":Source().AcceptsReturn()?L"Ctrl+Enter 应用":L"Enter 应用");
    ui::ToolTipService::SetToolTip(EditorHint(),box_value(EditorHint().Text()));
}
void MainWindow::select(std::string const& id) {
    if(id==editing && !drafting) return;
    if(draftCommits.pending()) { display(); afterDraft([this,id]{select(id);}); return; }
    if(drafting && !discard()) { display(); return; }
    compactEditor=true; layout();
    // The visible list selection and editor identity change together, before a
    // delayed engine reply. Typing or exporting now must target this exact row.
    bool was=updating; updating=true;
    editing=id; editor(selected());
    updating=was; display(); render();
    request({{"op","select"},{"id",id}},false,[this,id](Json const&){
        if(editing!=id) return;
        auto kind=text(selected(),"kind");
        if(kind=="image") originalImage();
        else if(kind=="plot3D") show(Page::Space);
        else if(kind=="geometry") show(Page::Geometry);
        else if(kind=="table" || selected().contains("chart")) show(Page::Statistics);
        else if(kind=="plot2D" && page!=Page::Plane) show(Page::Plane);
        else if(kind=="expression" && page==Page::Ink) show(Page::Calculate);
    });
}
bool MainWindow::discard() {
    return !drafting || MessageBoxW(hwnd,L"放弃尚未应用的输入？",L"Axiom",MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2)==IDYES;
}
void MainWindow::add(std::string kind) {
    if(draftCommits.pending()) { afterDraft([this,kind]{add(kind);}); return; }
    if(!discard()) return;
    compactEditor=true; layout();
    updating=true; editing.clear(); Rows().SelectedIndex(-1);
    editor(Json{{"kind",kind}}); updating=false;
    if(kind=="plot2D" && page!=Page::Geometry && page!=Page::Statistics) show(Page::Plane);
    if(kind=="plot3D" || kind=="curve") show(Page::Space);
    if(kind=="table") show(Page::Statistics);
    if(kind=="expression" && member(state(),"layers").empty()) show(Page::Calculate);
    Source().Focus(ux::FocusState::Programmatic); setTitle();
}
studio::DraftSnapshot MainWindow::currentDraft() {
    const auto index=Kind().SelectedIndex();
    return {documentEpoch,editorEpoch,editing,index<0?initialKind:kinds.at(index).first,to_string(Source().Text())};
}
void MainWindow::afterDraft(std::function<void()> action) {
    if(drafting || draftCommits.pending()) apply(false,std::move(action));
    else action();
}
void MainWindow::afterDraft(studio::DraftCoordinator::Action action) {
    if(drafting || draftCommits.pending()) applyTarget(false,std::move(action));
    else { const auto id=editing; action(id); }
}
void MainWindow::apply(bool next,std::function<void()> done) {
    applyTarget(next,done?studio::DraftCoordinator::Action([done=std::move(done)](std::string const&){done();}):nullptr);
}
void MainWindow::applyTarget(bool next,studio::DraftCoordinator::Action done) {
    if(ime || Kind().SelectedIndex()<0) return;
    auto draft=currentDraft();
    auto kind=draft.kind, source=draft.source;
    if(source.empty() && editing.empty()) {Source().Focus(ux::FocusState::Programmatic); return;}
    if(!drafting && !draftCommits.pending() && !editing.empty()) {
        if(done) { const auto id=editing; done(id); }
        if(next) add(kind);
        return;
    }
    if(done) done=[this,document=draft.document,action=std::move(done)](std::string const& id) {
        if(active && documentEpoch==document) action(id);
    };
    auto submitted=draftCommits.submit(std::move(draft),next,std::move(done));
    if(!submitted) { status(L"正在应用；后续操作将在当前草稿确认后继续。"); return; }
    Json q={{"op",editing.empty()?"add":"update"},{"kind",kind=="curve"?"plot3D":kind},{"source",source}};
    if(!editing.empty()) q["id"]=editing;
    if(kind=="curve" || (initialKind=="curve" && kind=="plot3D")) q["plotKind"]=kind=="curve"?"curve":"surface";
    previewTimer.Stop();
    request(q,false,[this,kind,submission=*submitted](Json const& result) {
        auto completion=draftCommits.complete(submission.token,currentDraft());
        if(!completion.accepted) return;
        // Bind a newly returned identity even if the user has typed since the
        // request. The next Apply must update that row, never add it again.
        const std::string confirmedID=text(result,"blockID",text(state(),"selected"));
        editing=confirmedID;
        if(submission.draft.sameInput(currentDraft())) {
            bool was=updating; updating=true; editor(selected()); updating=was;
            if(completion.actions.empty()) {
                if(kind=="plot3D" || kind=="curve") show(Page::Space);
                else if(kind=="plot2D" && (page==Page::Calculate || page==Page::Space)) show(Page::Plane);
                else if(kind=="expression" && member(state(),"layers").empty()) show(Page::Calculate);
                else if(kind=="table") show(Page::Statistics);
            }
            if(completion.actions.empty() && !completion.next) {
                Source().Focus(ux::FocusState::Programmatic); Source().SelectAll();
            }
        } else {
            initialKind=submission.draft.kind; initialSource=wide(submission.draft.source);
            updateDraft(); Apply().Content(box_value(L"应用"));
            status(L"上一次输入已应用；当前草稿已保留。");
        }
        display(); setTitle();
        if(completion.submitLatest) { apply(); return; }
        // A preceding selection callback may change editing. Every intention
        // waiting on this receipt still belongs to its confirmed draft.
        completion.performActions(confirmedID);
        if(completion.next) add(kind);
    },[this,token=submitted->token]{draftCommits.fail(token);});
}
void MainWindow::history(bool redo) {
    if(draftCommits.pending()) {afterDraft([this,redo]{history(redo);});return;}
    if(!drafting || discard()) request({{"op",redo?"redo":"undo"}});
}
void MainWindow::display() {
    if(!last || !active) return;
    bool was=updating; updating=true;
    Rows().Items().Clear();
    int index=0, indexOfSelection=-1;
    auto colors=theme();
    for(auto const& row:member(state(),"rows")) {
        auto id=text(row,"id");
        auto kind=text(row,"kind");
        if(id==editing) indexOfSelection=index;
        ui::Grid line;
        // The row includes empty space beside a short rendered formula. Keep
        // that space hit-testable so a right-click anywhere in the row reaches
        // its ContextFlyout instead of only the text/image pixels.
        line.Background(ux::Media::SolidColorBrush(Windows::UI::Color{0,0,0,0}));
        line.ColumnSpacing(9);
        ui::ColumnDefinition mark, body;
        mark.Width(px(19)); body.Width(star());
        line.ColumnDefinitions().Append(mark); line.ColumnDefinitions().Append(body);
        auto color=colors.color(text(member(row,"style"),"color"));
        ux::Shapes::Ellipse dot;
        dot.Width(13); dot.Height(13); dot.Fill(paint(color)); dot.Stroke(paint(color));
        dot.Opacity(flag(row,"enabled")?1:.25); dot.VerticalAlignment(ux::VerticalAlignment::Top); dot.Margin({0,9,0,0});
        line.Children().Append(dot);
        ui::StackPanel content; ui::Grid::SetColumn(content,1); content.Spacing(4);
        std::wstring name=value(row,"title");
        if(name.empty()) name=kindName(kind);
        auto tag=written(name,12); tag.Opacity(.76); tag.MaxLines(1);
        tag.TextTrimming(ux::TextTrimming::CharacterEllipsis);
        content.Children().Append(tag);
        auto source=value(row,"source");
        if(kind=="geometry") source=value(row,"value");
        if(kind=="image") source=value(row,"assetName");
        if(kind=="table") source=std::to_wstring(member(member(row,"table"),"rows").size())+L" 行 × "+
            std::to_wstring(member(member(row,"table"),"columns").size())+L" 列";
        if(kind=="slider") source+=L" = "+decimal(number(member(row,"slider"),"value"));
        auto formula=written(source.empty()?L"空行":source,kind=="note"?14:19);
        if(kind!="note") formula.FontFamily(ux::Media::FontFamily(L"Cambria Math, Microsoft YaHei UI"));
        formula.MaxLines(3); formula.TextTrimming(ux::TextTrimming::CharacterEllipsis);
        float allowed=std::max(90.f,static_cast<float>(Rows().ActualWidth())-90);
        auto structure=studio::formula(member(row,"ast"),source,20,allowed,raster(),colors);
        if(structure) content.Children().Append(structure);
        else content.Children().Append(formula);
        auto result=value(row,"value"), issue=value(row,"error");
        if(!issue.empty() || (!result.empty() && kind!="geometry" && result!=source)) {
            auto label=written(!issue.empty()?issue:L"= "+result,issue.empty()?17:13,issue.empty());
            label.MaxLines(3); label.TextTrimming(ux::TextTrimming::CharacterEllipsis);
            label.Foreground(paint(issue.empty()?colors.accent:colors.color("#C42B1C")));
            content.Children().Append(label);
        }
        if(kind=="slider" && row.contains("slider")) {
            auto const& data=row["slider"];
            ui::Slider slider;
            slider.Minimum(number(data,"minimum")); slider.Maximum(number(data,"maximum"));
            slider.StepFrequency(number(data,"step")); slider.Value(number(data,"value"));
            Auto::SetName(slider,source);
            slider.ValueChanged([this,id](auto&&,ui::Primitives::RangeBaseValueChangedEventArgs const& event){
                if(!updating) request({{"op","slider"},{"id",id},{"value",event.NewValue()}},false);
            });
            content.Children().Append(slider);
        }
        content.Opacity(flag(row,"enabled")?1:.5);
        line.Children().Append(content); line.ContextFlyout(context(id));
        Auto::SetName(line,name+L" "+source+L" "+result+L" "+issue);
        Rows().Items().Append(line);
        ++index;
    }
    Rows().SelectedIndex(indexOfSelection);
    if(indexOfSelection>=0) Rows().ScrollIntoView(Rows().SelectedItem());
    updating=was;
}

void MainWindow::render() {
    if(!active || !last) return;
    auto const& data=state();
    auto const& row=selected();
    auto colors=theme();
    auto w=static_cast<float>(Viewport().ActualWidth()), h=static_cast<float>(Viewport().ActualHeight());
    if(w<4 || h<4) return;
    if(page==Page::Ink) {paintInk();return;}
    if(page==Page::Calculate) {
        Detail().Children().Clear();
        auto append=[this](std::wstring const& line,double size,bool strong=false){
            auto label=written(line,size,strong);
            label.IsTextSelectionEnabled(true);
            Detail().Children().Append(label);
        };
        if(member(data,"rows").empty()) append(L"在工作表中输入算式，按 Enter 计算。",16);
        for(auto const& item:member(data,"rows")) {
            if(!flag(item,"enabled")) continue;
            auto kind=text(item,"kind");
            if(!text(item,"title").empty()) append(value(item,"title"),14,true);
            if(kind=="geometry" || kind=="image") append(kindName(kind),14);
            else {
                auto math=studio::formula(member(item,"ast"),value(item,"source"),24,std::max(120.f,w-60),raster(),colors);
                if(math) Detail().Children().Append(math);
                else append(value(item,"source"),kind=="note"?15:20);
            }
            auto result=value(item,"value");
            if(!result.empty() && result!=value(item,"source")) append(L"=  "+result,23,true);
            if(item.contains("error")) append(value(item,"error"),14);
            for(auto const& note:member(item,"notes")) append(wide(note.get<std::string>()),13);
            ui::Border divider; divider.Height(1); divider.Background(paint(colors.major));
            Detail().Children().Append(divider);
        }
        AnalysisHeading().Text(flag(row,"exact")?L"精确值":L"所选内容");
        Readout().Text(value(row,"value").empty()?kindName(text(row,"kind")):value(row,"value"));
        return;
    }
    if(!dragging) graph.bounds=studio::Bounds::from(data,w,h);
    graph.bounds.width=w;graph.bounds.height=h;
    studio::Surface output(w,h,raster(),colors);
    graph.draw(output,data,page==Page::Space);
    CanvasImage().Source(output.image());
    std::wstring report,heading;
    auto append=[&](std::wstring const& point){
        if(!report.empty()) report+=L"     ";
        report+=point;
    };
    if(page==Page::Space) {
        size_t vertices=0,triangles=0;
        for(auto const& layer:member(data,"layers")) if(number(layer,"dimension")==3) {
            vertices+=member(layer,"vertices").size()/3; triangles+=member(layer,"indices").size()/3;
            for(auto const& line:member(layer,"lines")) vertices+=line.size()/3;
        }
        heading=L"三维视图";
        report=vertices?std::to_wstring(vertices)+L" 个顶点   ·   "+std::to_wstring(triangles)+L" 个三角面":L"插入三维曲面或空间曲线";
    } else if(page==Page::Geometry) {
        heading=L"几何构造";
        report=graph.selectedNodes.empty()?L"单击空白处添加点，拖动点改变构造":L"已选 "+std::to_wstring(graph.selectedNodes.size())+L" 个对象，右键选择构造";
    } else if(page==Page::Statistics || row.contains("chart")) {
        heading=L"统计摘要";
        for(auto const& current:member(data,"rows")) {
            auto const& chart=member(current,"chart");
            if(chart.contains("histogram")) append(L"直方图 "+std::to_wstring(chart["histogram"]["bins"].size())+L" 组");
            if(chart.contains("dotplot")) append(L"点图 "+std::to_wstring(chart["dotplot"]["points"].size())+L" 项");
            if(chart.contains("boxplot")) append(L"中位数 "+decimal(number(chart["boxplot"],"median")));
        }
        if(report.empty()) report=L"导入表格或输入 histogram、boxplot、dotplot";
    } else {
        heading=L"交点";
        for(auto const& pt:member(data,"features")) if(text(pt,"kind")=="intersection") append(coordinates(pt));
        if(report.empty()){
            heading=L"关键点";
            for(auto const& pt:member(data,"features")) append(feature(pt)+L" "+coordinates(pt));
        }
        if(report.empty()) {
            heading=L"图形范围";
            report=L"x ∈ ["+decimal(graph.bounds.left)+L", "+decimal(graph.bounds.right)+L"]     y ∈ ["+
                decimal(graph.bounds.bottom)+L", "+decimal(graph.bounds.top)+L"]";
        }
    }
    if(!value(row,"error").empty()) {heading=L"请检查输入";report=value(row,"error");}
    AnalysisHeading().Text(heading); Readout().Text(report);
    Auto::SetName(CanvasImage(),std::wstring(BoardTitle().Text())+L" · "+heading+L" "+report);
}
void MainWindow::refreshPreview() {
    if(!drafting || ime || Kind().SelectedIndex()<0 || Kind().SelectedIndex()>3 || Source().Text().empty()) {
        PreviewScroll().Visibility(V::Collapsed); return;
    }
    request({{"op","preview"},{"source",to_string(Source().Text())}},false,[this](Json const& result){
        auto math=studio::formula(member(result,"ast"),value(result,"source"),21,1600,raster(),theme());
        if(math && !narrow) {
            Preview().Width(math.Width()); Preview().Height(math.Height()); Preview().Source(math.Source());
            Auto::SetName(Preview(),Source().Text());
            PreviewScroll().Visibility(V::Visible);
        } else PreviewScroll().Visibility(V::Collapsed);
        EditorHint().Text(L"Enter 应用");
        ui::ToolTipService::SetToolTip(EditorHint(),box_value(L"按 Enter 应用公式"));
    });
}
void MainWindow::zoom(float x,float y,double factor) {
    if(page==Page::Space) request({{"op","orbit"},{"zoom",factor}},false);
    else {
        graph.bounds.zoom(x,y,factor); request(graph.bounds.settings(),false);
    }
}
void MainWindow::gestures() {
    auto view=CanvasImage();
    view.PointerWheelChanged([this](auto&&,input::PointerRoutedEventArgs const& e) {
        if(page==Page::Ink)return;
        auto p=e.GetCurrentPoint(CanvasImage());
        if(p.Properties().IsHorizontalMouseWheel()) return;
        e.Handled(true);
        zoom(p.Position().X,p.Position().Y,std::pow(.84,p.Properties().MouseWheelDelta()/120.));
    });
    view.PointerPressed([this](auto&&,input::PointerRoutedEventArgs const& e){
        if(page==Page::Ink){safe([&]{beginInk(e);});return;}
        auto point=e.GetCurrentPoint(CanvasImage());
        if(point.Properties().IsRightButtonPressed()) return;
        anchor={point.Position().X,point.Position().Y};
        anchored=graph.bounds;
        captured=graph.nearest(anchor,15);
        if (page==Page::Geometry && (!captured || !captured->target.contains("node"))) captured=graph.geometryAt(anchor,10);
        dragging=CanvasImage().CapturePointer(e.Pointer());
        e.Handled(true);
    });
    view.PointerMoved([this](auto&&,input::PointerRoutedEventArgs const& e){
        if(page==Page::Ink){safe([&]{appendInk(e,false);});return;}
        auto p=e.GetCurrentPoint(CanvasImage()).Position();
        if(page!=Page::Space) Coordinates().Text(L"x   "+decimal(graph.bounds.x(p.X))+L"       y   "+decimal(graph.bounds.y(p.Y)));
        if(!dragging)return;
        if(page==Page::Space) {
            if(!outstanding)request({{"op","orbitPreview"},{"dx",(p.X-anchor.x)*.4},{"dy",(p.Y-anchor.y)*.4}},false,
                [this](Json const& camera) {
                    if(dragging && page==Page::Space){graph.cameraPreview=camera;render();}
                });
            return;
        }
        if(captured && captured->movable) return;
        graph.bounds=anchored; graph.bounds.pan(p.X-anchor.x,p.Y-anchor.y);
        safe([&]{render();});
    });
    view.PointerReleased([this](auto&&,input::PointerRoutedEventArgs const& e){
        if(page==Page::Ink){safe([&]{appendInk(e,true);});return;}
        if(!dragging) return;
        auto p=e.GetCurrentPoint(CanvasImage()).Position();
        float dx=p.X-anchor.x, dy=p.Y-anchor.y;
        bool moved=std::hypot(dx,dy)>3;
        dragging=false; CanvasImage().ReleasePointerCapture(e.Pointer());
        e.Handled(true);
        safe([&] {
            if(page==Page::Space) {
                graph.cameraPreview.reset();
                if(!moved) render();
                if(moved) request({{"op","orbit"},{"dx",dx*.4},{"dy",dy*.4}},false);
                return;
            }
            if(captured && moved && captured->movable) {
                Json q=captured->target;
                q["op"]="drag"; q["x"]=anchored.x(p.X); q["y"]=anchored.y(p.Y);
                const bool replaceEditor=!drafting && !draftCommits.pending();
                afterDraft([this,q,replaceEditor]{request(q,replaceEditor);}); return;
            }
            if(moved) {
                auto viewport=anchored; viewport.pan(dx,dy);
                request(viewport.settings(),false); return;
            }
            graph.bounds=anchored;
            if(page==Page::Geometry) {
                if (captured && captured->target.contains("node")) {
                    auto id=text(captured->target,"node");
                    auto owner=text(captured->target,"id");
                    if(owner!=geometryOwner) {
                        graph.selectedNodes.clear();
                        geometryOwner=owner;
                    }
                    if(!owner.empty() && owner!=editing && !drafting && !draftCommits.pending()) {
                        request({{"op","select"},{"id",owner}},true);
                    }
                    auto found=std::find(graph.selectedNodes.begin(),graph.selectedNodes.end(),id);
                    if(found==graph.selectedNodes.end()) graph.selectedNodes.push_back(id);
                    else graph.selectedNodes.erase(found);
                    render();
                } else {
                    Json q={{"op","construct"},{"kind","point"},{"x",anchored.x(p.X)},{"y",anchored.y(p.Y)}};
                    if(!geometryOwner.empty()) q["id"]=geometryOwner;
                    else if(text(selected(),"kind")=="geometry") q["id"]=editing;
                    else q["newGroup"]=true;
                    afterDraft([this,q]{request(q,true,[this](Json const&){geometryOwner=text(state(),"selected");});});
                }
            } else if(captured && captured->clickable) {
                auto q=captured->target; q["op"]="click";
                const bool replaceEditor=!drafting && !draftCommits.pending();
                afterDraft([this,q,replaceEditor]{request(q,replaceEditor);});
            } else {
                graph.focus=captured;
                render();
            }
        });
    });
    view.PointerCaptureLost([this](auto&&,auto&&){
        penDown=false;
        if(dragging) {dragging=false;graph.cameraPreview.reset();safe([this]{render();});}
    });
    view.PointerExited([this](auto&&,auto&&){ Coordinates().Text(L""); });
    view.RightTapped([this](auto&&,input::RightTappedRoutedEventArgs const& e) {
        auto flyout=ui::MenuFlyout();
        if(page==Page::Ink) {
            flyout.Items().Append(item(L"识别公式",[this]{recognize();}));
            flyout.Items().Append(item(L"导出原始笔迹",[this]{saveInk();}));
        } else if(page==Page::Geometry) {
            for(auto [name,kind]:std::vector<std::pair<std::wstring,std::string>>{{L"线段","segment"},{L"直线","line"},{L"射线","ray"},
                {L"交点","intersection"},{L"另一个交点","otherIntersection"},{L"平行线","parallel"},{L"垂线","perpendicular"},
                {L"镜像","reflect"},{L"逆时针旋转…","rotate"},{L"缩放…","dilate"},
                {L"向量","vector"},{L"中点","midpoint"},{L"以第一点为圆心作圆","circle"},{L"圆弧","arc"},
                {L"三角形或多边形","polygon"},{L"角","angle"},{L"外接圆","circumcircle"},{L"垂直平分线","bisector"}})
                flyout.Items().Append(item(name,[this,kind]{
                    Json q={{"op","construct"},{"kind",kind},{"nodes",graph.selectedNodes}};
                    if(!geometryOwner.empty()) q["id"]=geometryOwner;
                    else if(text(selected(),"kind")=="geometry") q["id"]=editing;
                    else {error(L"请先选择同一几何构造中的对象。");return;}
                    if(kind=="otherIntersection") {q["kind"]="intersection";q["branch"]=1;}
                    auto done=[this](Json const&){graph.selectedNodes.clear();render();};
                    if(kind=="rotate" || kind=="dilate") {
                        bool rotate=kind=="rotate";
                        dialog(rotate?L"绕选定点旋转":L"以选定点为中心缩放",{{rotate?L"角度（弧度）":L"倍数",rotate?L"1.5707963267948966":L"2"}},
                            [this,done,rotate,q](auto const& values) mutable {
                                q[rotate?"angle":"factor"]=studio::parseNumber(utf8(values.front()));
                                afterDraft([this,q,done]{request(q,false,done);});
                            });
                    } else afterDraft([this,q,done]{request(q,false,done);});
                }));
            flyout.Items().Append(item(L"取消选择",[this]{graph.selectedNodes.clear();render();}));
        } else {
            flyout.Items().Append(item(L"复制关键读数",[this]{copy(std::wstring(Readout().Text()));}));
            flyout.Items().Append(item(L"坐标范围",[this]{settings(true);}));
            flyout.Items().Append(item(L"导出 PNG",[this]{exportAs(L"png");}));
        }
        flyout.ShowAt(CanvasImage(),e.GetPosition(CanvasImage())); e.Handled(true);
    });
}

Path MainWindow::choose(bool write,std::wstring extension,std::wstring name) {
    com_ptr<IFileDialog> dialog;
    check_hresult(CoCreateInstance(write?CLSID_FileSaveDialog:CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(dialog.put())));
    FILEOPENDIALOGOPTIONS options{};
    check_hresult(dialog->GetOptions(&options));
    check_hresult(dialog->SetOptions(options|FOS_FORCEFILESYSTEM|FOS_PATHMUSTEXIST|FOS_NOCHANGEDIR|(write?FOS_OVERWRITEPROMPT:FOS_FILEMUSTEXIST)));
    std::wstring filter=L"*."+extension;
    COMDLG_FILTERSPEC output[]={{L"Axiom",filter.c_str()}};
    COMDLG_FILTERSPEC input[]={{L"可打开的文档",L"*.axiom;*.json;*.md;*.markdown;*.tex;*.latex;*.mathml;*.mml;*.csv;*.tsv;*.png;*.jpg;*.jpeg;*.tiff;*.pdf;*.svg"},
        {L"Axiom 工作区",L"*.axiom"},{L"表格",L"*.csv;*.tsv"},{L"公式与笔记",L"*.tex;*.md;*.mathml;*.mml"},{L"所有文件",L"*.*"}};
    if(write) {
        check_hresult(dialog->SetFileTypes(1,output));
        check_hresult(dialog->SetDefaultExtension(extension.c_str()));
        for(auto& ch:name) if(wcschr(L"\\/:*?\"<>|",ch)) ch=L'_';
        if(!name.empty()) dialog->SetFileName(name.c_str());
    } else check_hresult(dialog->SetFileTypes(ARRAYSIZE(input),input));
    HRESULT hr=dialog->Show(hwnd);
    if(hr==HRESULT_FROM_WIN32(ERROR_CANCELLED)) return {};
    check_hresult(hr);
    com_ptr<IShellItem> shell;
    check_hresult(dialog->GetResult(shell.put()));
    PWSTR raw=nullptr;
    check_hresult(shell->GetDisplayName(SIGDN_FILESYSPATH,&raw));
    Path result(raw); CoTaskMemFree(raw);
    return result;
}
void MainWindow::launch(Path const& path,bool exampleFile,bool recoveredFile) {
    if(last && (drafting || flag(state(),"dirty"))) {
        if(MessageBoxW(hwnd,L"当前文档有未保存的更改，继续将放弃这些更改。",L"Axiom",MB_OKCANCEL|MB_DEFBUTTON2|MB_ICONWARNING)!=IDOK) return;
    }
    if(!preserveInk()) return;
    cancelInkRequests(); draftCommits.cancel();
    ++documentEpoch;
    CanvasImage().IsHitTestVisible(false);
    Json q={{"op",path.empty()?"new":(recoveredFile?"recover":exampleFile?"example":"open")},{"discard",true}};
    if(path.empty()) q["title"]="未命名";
    else q["path"]=utf8(path.wstring());
    auto serial=editSerial;
    request(q,false,[this,serial,recoveredFile](Json const&){
        CanvasImage().IsHitTestVisible(true);
        if(recoveredFile) retainRecoverySource();
        else {preserveRecovery=false; clearRecovery();}
        documentInkChanged();
        if(editSerial==serial) load(state(),true);
        else {
            editing.clear(); ++editorEpoch; initialSource.clear();
            updateDraft(); display();
        }
        auto kind=text(selected(),"kind");
        if(kind=="image") originalImage();
        else if(kind=="plot3D") show(Page::Space);
        else if(kind=="table" || selected().contains("chart")) show(Page::Statistics);
        else if(kind=="geometry") show(Page::Geometry);
        else if(kind=="plot2D" || !member(state(),"layers").empty()) show(Page::Plane);
        else show(Page::Calculate);
        if(member(state(),"rows").empty() && !drafting) add("expression");
        diagnose("Workspace ready");
    },[this]{CanvasImage().IsHitTestVisible(true);});
}
void MainWindow::example(std::wstring const& name) {
    if(name.empty() || Path(name).filename().wstring()!=name) throw hresult_invalid_argument();
    launch(studio::executable().parent_path()/L"Examples"/(name+L".axiom"),true);
}
void MainWindow::open(bool append) {
    auto file=choose(false);
    if(file.empty()) return;
    if(append) importHere(file);
    else launch(file);
}
void MainWindow::save(bool as,bool close) {
    if(!engine || !engine->available()) {status(L"计算进程不可用。请先从“文件”重启并恢复草稿，再保存。");return;}
    auto attempt=closeIntent;
    if(drafting || draftCommits.pending()) {
        apply(false,[this,as,close,attempt]{if(!close || closeIntent==attempt) save(as,close);});return;
    }
    Json q={{"op","save"}};
    auto previous=value(state(),"path");
    if(previous.empty() || as) {
        auto file=choose(true,L"axiom",value(state(),"title")+L".axiom");
        if(file.empty()) return;
        if(file.extension()!=L".axiom") {error(L"请用 .axiom 扩展名保存工作区。");return;}
        if(previous.empty() || file!=Path(previous)) q["path"]=utf8(file.wstring());
    }
    request(q,false,[this,close,attempt](Json const&){
        // This receipt only confirms the save that was sent. A style, geometry
        // edit or another request made while it was pending must not be treated
        // as saved merely because this older reply has dirty=false.
        bool closeRequested=close && closeIntent==attempt;
        bool inkApproved=!inkDirty || (closeRequested && inkSession.revisionGeneration()==closeInkRevision);
        bool settled=outstanding==0 && !draftCommits.pending() && !drafting && !flag(state(),"dirty") &&
            inkApproved && !penDown && !dragging && !ime;
        if(settled) {preserveRecovery=false; clearRecovery();}
        status(L"已保存到 "+value(state(),"path")+
            (close && !settled ? L"。仍有新输入或未完成的操作；窗口和恢复副本已保留，请检查后再次关闭。" : L""));
        if(closeRequested && settled) { acceptingClose=true; Close(); }
    });
}
void MainWindow::exportAs(std::wstring ext) {
    afterDraft([this,ext](std::string const& id){exportTarget(ext,id);});
}
void MainWindow::exportTarget(std::wstring ext,std::string id) {
    auto target=choose(true,ext,value(state(),"title")+L"."+ext);
    if(target.empty()) return;
    if(_wcsicmp(target.extension().c_str(),(L"."+ext).c_str())!=0) {error(L"文件扩展名与格式不匹配。");return;}
    if(ext==L"png" && page!=Page::Calculate) {
        if (page==Page::Ink) { error(L"手写区可使用“导出笔迹”保存原始点。");return; }
        studio::Surface surface(graph.bounds.width,graph.bounds.height,std::max(2.f,raster()),theme());
        graph.draw(surface,state(),page==Page::Space);
        surface.save(target);
        status(L"已导出 "+target.wstring());
    } else {
        Json q={{"op","export"},{"format",utf8(ext)},{"path",utf8(target.wstring())},{"overwrite",true}};
        if(ext==L"csv" || ext==L"tsv" || ext==L"svg") {
            if(id.empty()) {error(L"请先选择要导出的表格或图形。");return;}
            q["id"]=id;
        }
        request(q,false,
            [this,target](auto const&){status(L"已导出 "+target.wstring());});
    }
}
ui::MenuFlyoutItem MainWindow::item(std::wstring const& title,std::function<void()> action,std::wstring const& key) {
    ui::MenuFlyoutItem choice;
    choice.Text(title);
    if(!key.empty()) choice.KeyboardAcceleratorTextOverride(key);
    choice.Click([weak=get_weak(),action=std::move(action)](auto&&,auto&&){if(auto self=weak.get())self->safe(action);});
    return choice;
}
void MainWindow::addMenu(ui::MenuBarItem const& menu,std::wstring const& title,std::function<void()> action,std::wstring const& key) {
    menu.Items().Append(item(title,std::move(action),key));
}
ui::MenuFlyout MainWindow::context(std::string const& id) {
    ui::MenuFlyout menu;
    for (auto [title,op]:std::vector<std::pair<std::wstring,std::string>>{
        {L"编辑","select"},{L"启用或停用","toggle"},{L"创建副本","duplicate"},{L"删除","delete"}}) {
        menu.Items().Append(item(title,[this,id,op]{
            if(discard()) request({{"op",op},{"id",id}});
        }));
    }
    menu.Items().Append(item(L"颜色和线宽…",[this,id]{
        auto const& rows=member(state(),"rows");
        for(auto const& row:rows) if(text(row,"id")==id) {
            auto const& style=member(row,"style");
            dialog(L"图形样式",{{L"颜色  #RRGGBB",value(style,"color")},{L"线宽",editable(number(style,"lineWidth"))},
                {L"不透明度  0–1",editable(number(style,"opacity"))},{L"颜色公式",value(style,"colorExpression")}},
                [this,id](std::vector<std::wstring> const& fields) {
                    request({{"op","style"},{"id",id},{"color",utf8(fields[0])},{"lineWidth",studio::parseNumber(utf8(fields[1]),std::numeric_limits<double>::denorm_min())},
                        {"opacity",studio::parseNumber(utf8(fields[2]),0,1)},{"colorExpression",utf8(fields[3])}},false);
                });
        }
    }));
    menu.Items().Append(item(L"复制输入内容",[this,id]{
        for(auto const& row:member(state(),"rows")) if(text(row,"id")==id) copy(value(row,"source"));
    }));
    return menu;
}
void MainWindow::menus() {
    addMenu(Files(),L"新建窗口",[]{studio::newWindow();},L"Ctrl+N");
    addMenu(Files(),L"打开…",[this]{open();},L"Ctrl+O");
    addMenu(Files(),L"在新窗口中打开…",[this]{auto p=choose(false);if(!p.empty()) studio::newWindow(p);});
    addMenu(Files(),L"保存",[this]{save();},L"Ctrl+S");
    addMenu(Files(),L"另存为…",[this]{save(true);},L"Ctrl+Shift+S");
    addMenu(Files(),L"导入到当前文档…",[this]{open(true);});
    ui::MenuFlyoutSubItem exports; exports.Text(L"导出");
    for(auto const& ext:{L"json",L"md",L"tex",L"mathml",L"csv",L"tsv",L"svg",L"png",L"pdf"}) {
        exports.Items().Append(item(std::wstring(L".")+ext,[this,ext]{exportAs(ext);}));
    }
    Files().Items().Append(exports);
    addMenu(Files(),L"关闭窗口",[this]{Close();},L"Alt+F4");
    addMenu(Edits(),L"撤销",[this]{history(false);},L"Ctrl+Z");
    addMenu(Edits(),L"重做",[this]{history(true);},L"Ctrl+Y");
    addMenu(Edits(),L"查找…",[this]{search();},L"Ctrl+F");
    addMenu(Edits(),L"重命名…",[this]{
        dialog(L"文档标题",{{L"名称",value(state(),"title")}},[this](auto const& f) {
            request({{"op","settings"},{"title",utf8(f[0])}},false);
        });
    });
    addMenu(Edits(),L"复制读数",[this]{copy(std::wstring(Readout().Text()));});
    addMenu(Edits(),L"删除所选行",[this]{if(discard())request({{"op","delete"},{"id",editing}});});
    ui::MenuFlyout insertMenu;
    for(auto [kind,title]:kinds) {
        auto action=[this,kind]{add(kind);};
        addMenu(Insert(),title,action); insertMenu.Items().Append(item(title,action));
    }
    AddMenu().Flyout(insertMenu);
    addMenu(Insert(),L"从文件导入…",[this]{open(true);});
    mathMenus();
    addMenu(Tools(),L"运行所选动作",[this]{afterDraft([this](std::string const& id){request({{"op","run"},{"id",id}},false);});});
    addMenu(Tools(),L"播放或暂停滑块与定时器",[this]{
        auto operation=flag(state(),"playing")?"stop":"play";
        afterDraft([this,operation](std::string const& id){request({{"op",operation},{"id",id}},false);});
    });
    for(auto [name,kind]:std::vector<std::pair<std::wstring,std::string>>{
        {L"表格 · 直方图","histogram"},{L"表格 · 点图","dotplot"},{L"表格 · 箱线图","boxplot"}}) {
        addMenu(Tools(),name,[this,kind]{
            tableDraft([this,kind](studio::DraftSnapshot const& draft,Json const& table) {
                std::wstring names;
                auto const& columns=member(table,"columns");
                for(size_t index=0;index<columns.size() && index<8;++index) {
                    if(index) names+=L"   ";
                    names+=std::to_wstring(index+1)+L" "+wide(columns[index].get<std::string>());
                }
                dialog(L"表格绘图",{{L"列号   "+names,L"1"},{L"组距",L"1"}},[this,kind,draft,count=columns.size()](auto const& f) {
                    if(!checkTableDraft(draft)) return;
                    int column=studio::parseInteger(utf8(f[0]),1,static_cast<int>(std::min<size_t>(count,10000)))-1;
                    double width=studio::parseNumber(utf8(f[1]),std::numeric_limits<double>::denorm_min());
                    afterDraft([this,kind,column,width](std::string const& id){
                        request({{"op","chart"},{"id",id},{"kind",kind},{"column",column},{"width",width}},false,
                            [this](auto const&){show(Page::Statistics);});
                    });
                });
            });
        });
    }
    for(auto [name,mode]:std::vector<std::pair<std::wstring,Page>>{
        {L"计算",Page::Calculate},{L"二维图形",Page::Plane},{L"三维图形",Page::Space},{L"动态几何",Page::Geometry},{L"统计图",Page::Statistics}})
        addMenu(ViewMenu(),name,[this,mode]{show(mode);});
    addMenu(ViewMenu(),L"手写与图片",[this]{show(Page::Ink);},L"Ctrl+I");
    addMenu(ViewMenu(),L"显示或隐藏网格",[this]{request({{"op","settings"},{"showGrid",!graph.showGrid}},false);});
    addMenu(ViewMenu(),L"坐标范围…",[this]{settings(true);});
    addMenu(ViewMenu(),L"跟随系统",[this]{setTheme(ux::ElementTheme::Default);});
    addMenu(ViewMenu(),L"浅色",[this]{setTheme(ux::ElementTheme::Light);});
    addMenu(ViewMenu(),L"深色",[this]{setTheme(ux::ElementTheme::Dark);});
    addMenu(ViewMenu(),L"计算设置…",[this]{settings(false);});
    for(auto [title,file]:std::vector<std::pair<std::wstring,std::wstring>>{{L"抛物线与直线",L"Intersections"},
        {L"精确计算",L"Exact"},{L"滑块与函数",L"Motion"},{L"波纹曲面",L"Waves"},{L"统计分布",L"Distributions"},{L"三角形与外接圆",L"Geometry"}})
        addMenu(HelpMenu(),L"示例 · "+title,[this,file]{example(file);});
    addMenu(HelpMenu(),L"快捷操作",[this]{
        info(L"快捷操作",L"Enter 应用输入，Ctrl+Enter 添加下一行。\nCtrl+N 打开独立窗口，Ctrl+O 打开，Ctrl+S 保存。\n拖动画布平移或旋转三维图形，滚轮缩放。\n在几何视图中单击添加点，再点选多个点并右键作图。\n在工作表中右键一行可修改颜色、隐藏或复制。");
    });
    addMenu(HelpMenu(),L"关于 Axiom",[this]{
        info(L"关于 Axiom",std::wstring(AXIOM_DISPLAY_VERSION)+L"\nWindows x64 · WinUI 3\n\n文档保存在本地。第三方许可随应用提供。");
    });
}
void MainWindow::shortcut(Key key,Mods mods,std::function<void()> action) {
    input::KeyboardAccelerator binding; binding.Key(key); binding.Modifiers(mods);
    binding.Invoked([this,action](auto&&,auto const& args){
        if(ime) return;
        args.Handled(true); safe(action);
    });
    Root().KeyboardAccelerators().Append(binding);
}
void MainWindow::keys() {
    shortcut(Key::N,Mods::Control,[]{studio::newWindow();});
    shortcut(Key::O,Mods::Control,[this]{open();});
    shortcut(Key::S,Mods::Control,[this]{save();});
    shortcut(Key::S,Mods::Control|Mods::Shift,[this]{save(true);});
    shortcut(Key::F,Mods::Control,[this]{search();});
    shortcut(Key::Enter,Mods::Control,[this]{apply(true);});
    shortcut(Key::Z,Mods::Control,[this]{if(drafting && Source().CanUndo()) Source().Undo();else history(false);});
    shortcut(Key::Y,Mods::Control,[this]{if(drafting && Source().CanRedo()) Source().Redo();else history(true);});
    shortcut(Key::Z,Mods::Control|Mods::Shift,[this]{history(true);});
    shortcut(Key::I,Mods::Control,[this]{show(Page::Ink);});
    shortcut(Key::Number1,Mods::Control,[this]{show(Page::Calculate);});
    shortcut(Key::Number2,Mods::Control,[this]{show(Page::Plane);});
    shortcut(Key::Number3,Mods::Control,[this]{show(Page::Space);});
    shortcut(Key::Escape,Mods::None,[this]{
        if(drafting) {updating=true;editor(selected());updating=false;setTitle();}
        graph.selectedNodes.clear();graph.focus.reset();render();
    });
    shortcut(Key::D,Mods::Control|Mods::Shift,[this]{setTheme(ux::ElementTheme::Dark);});
    shortcut(Key::L,Mods::Control|Mods::Shift,[this]{setTheme(ux::ElementTheme::Light);});
    shortcut(Key::F6,Mods::None,[this]{Source().Focus(ux::FocusState::Keyboard);});
}
void MainWindow::titleColors() {
    auto colors=theme();
    auto bar=AppWindow().TitleBar();
    if (!Microsoft::UI::Windowing::AppWindowTitleBar::IsCustomizationSupported()) return;
    if (colors.contrast) {
        bar.ButtonForegroundColor(nullptr);bar.ButtonInactiveForegroundColor(nullptr);
        bar.ButtonHoverForegroundColor(nullptr);bar.ButtonPressedForegroundColor(nullptr);
    } else {
        auto foreground=paint(colors.foreground).Color();
        bar.ButtonForegroundColor(foreground);
        bar.ButtonInactiveForegroundColor(paint(colors.muted).Color());
        bar.ButtonHoverForegroundColor(foreground);
        bar.ButtonPressedForegroundColor(foreground);
    }
}
void MainWindow::setTheme(ux::ElementTheme value) {
    Root().RequestedTheme(value); preferenceChanged(L"Theme",static_cast<DWORD>(value)); titleColors(); display(); render();
    diagnose("Theme "+std::to_string(static_cast<int>(value)));
}
void MainWindow::settings(bool bounds) {
    auto const& s=member(state(),"settings");
    if(bounds) {
        dialog(L"坐标范围",{{L"x 最小值",editable(number(s,"xMin"))},{L"x 最大值",editable(number(s,"xMax"))},
            {L"y 最小值",editable(number(s,"yMin"))},{L"y 最大值",editable(number(s,"yMax"))},
            {L"z 最小值",editable(number(s,"zMin"))},{L"z 最大值",editable(number(s,"zMax"))}},
            [this](auto const& fields){
                std::array<double,6> values;
                for(size_t i=0;i<values.size();++i) values[i]=studio::parseNumber(utf8(fields[i]));
                if(values[0]>=values[1] || values[2]>=values[3] || values[4]>=values[5])
                    throw hresult_invalid_argument(L"每个坐标轴的最小值必须小于最大值。");
                if(!std::isfinite(values[1]-values[0]) || !std::isfinite(values[3]-values[2]) || !std::isfinite(values[5]-values[4]))
                    throw hresult_invalid_argument(L"坐标范围超出了可表示的有限跨度。");
                request({{"op","settings"},{"xMin",values[0]},{"xMax",values[1]},
                    {"yMin",values[2]},{"yMax",values[3]},{"zMin",values[4]},{"zMax",values[5]}},false);
            });
    } else {
        dialog(L"计算设置",{{L"精度（1–256 位，超过 15 位时使用专业模式）",decimal(number(s,"precision",15))}},
            [this](auto const& fields){
                int digits=studio::parseInteger(utf8(fields.front()),1,256);
                request({{"op","settings"},{"precision",digits},{"mode",digits>15?"professional":text(state(),"mode")}},false);
            });
    }
}
void MainWindow::search() {
    dialog(L"查找",{{L"公式、数据或名称",L""}},[this](auto const& q){
        for(auto const& row:member(state(),"rows"))
            if((value(row,"source")+L" "+value(row,"title")).find(q[0])!=std::wstring::npos) {
                select(text(row,"id"));return;
            }
        status(L"未找到匹配的内容");
    });
}
fire_and_forget MainWindow::dialog(std::wstring title,std::vector<std::pair<std::wstring,std::wstring>> fields,
                                    std::function<void(std::vector<std::wstring> const&)> action) {
    auto lifetime=get_strong();
    auto document=documentEpoch;
    try {
        ui::ContentDialog box;
        box.XamlRoot(Root().XamlRoot());
        box.RequestedTheme(Root().ActualTheme());
        box.Title(box_value(hstring(title))); box.PrimaryButtonText(L"确定"); box.CloseButtonText(L"取消");
        box.DefaultButton(ui::ContentDialogButton::Primary);
        ui::StackPanel form; form.Spacing(10);
        std::vector<ui::TextBox> edits;
        for(auto const& [name,value]:fields) {
            ui::TextBox entry; entry.Header(box_value(hstring(name))); entry.Text(value); Auto::SetName(entry,name);
            form.Children().Append(entry); edits.push_back(entry);
        }
        ui::ScrollViewer scroller;
        scroller.MaxHeight(std::max(140.,Root().ActualHeight()*.56)); scroller.Content(form); box.Content(scroller);
        if(co_await box.ShowAsync()==ui::ContentDialogResult::Primary && active && document==documentEpoch) {
            std::vector<std::wstring> updates;
            for(auto const& entry:edits) updates.emplace_back(entry.Text());
            safe([&]{action(updates);});
        }
    } catch (hresult_error const& e) { if(active) error(std::wstring(e.message())); }
}
void MainWindow::details() {
    std::wstring details;
    for(auto const& pt:member(state(),"features"))
        details+=feature(pt)+L"   "+coordinates(pt)+(flag(pt,"isProven")?L"   已验证":L"   数值候选")+L"\n";
    if(!text(state(),"derivative").empty()) details+=L"\n导数   "+value(state(),"derivative")+L"\n";
    for(auto const& condition:member(state(),"conditions")) details+=L"条件   "+wide(condition.get<std::string>())+L"\n";
    if(selected().contains("chart")) details+=L"\n"+wide(selected()["chart"].dump(2));
    if(selected().contains("error")) details+=L"\n"+value(selected(),"error");
    if(!text(state(),"analysisError").empty()) details+=L"\n"+value(state(),"analysisError");
    if(details.empty()) details=std::wstring(Readout().Text());
    info(L"分析详情",details);
}
void MainWindow::info(std::wstring const& title,std::wstring const& detail) {
    report(title,detail,false);
}
}
