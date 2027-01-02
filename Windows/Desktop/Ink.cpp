#include "pch.h"
#include "MainWindow.xaml.h"
#include "AtomicFile.h"

namespace winrt::Axiom::implementation {
using studio::text;
using studio::member;
using studio::flag;
using studio::number;
using Auto=ux::Automation::AutomationProperties;
using V=ux::Visibility;
namespace data=Windows::ApplicationModel::DataTransfer;
namespace {
std::string strokeID() {
    GUID guid{};
    check_hresult(CoCreateGuid(&guid));
    wchar_t buffer[40]{};
    if(StringFromGUID2(guid,buffer,40)!=39) throw hresult_error(E_FAIL);
    return to_string(std::wstring_view(buffer+1,36));
}
bool picture(Path const& file) {
    auto ext=file.extension().wstring();
    for(auto const* supported:{L".png",L".jpg",L".jpeg",L".tiff"}) if(!_wcsicmp(ext.c_str(),supported)) return true;
    return false;
}
}
void MainWindow::inkEvents() {
    InkUndo().Click([this](auto&&,auto&&){
        if(!ink.empty()) { ink.pop_back(); inkSession.edited(); inkDirty=!ink.empty(); safe([this]{paintInk();}); }
    });
    InkReset().Click([this](auto&&,auto&&){ safe([this]{resetInk();}); });
    Picture().Click([this](auto&&,auto&&){
        safe([this]{
            auto file=choose(false);
            if(file.empty())return;
            if(!picture(file)) {error(L"请选择 PNG、JPEG 或 TIFF 图片。");return;}
            importHere(file);
        });
    });
    ReadPicture().Click([this](auto&&,auto&&){safe([this]{recognize();});});
    Root().DragOver([](auto&&,ux::DragEventArgs const& args){
        if(args.DataView().Contains(data::StandardDataFormats::StorageItems())) {
            args.AcceptedOperation(data::DataPackageOperation::Copy); args.Handled(true);
        }
    });
    Root().Drop([this](auto&&,ux::DragEventArgs const& args){dropped(args);});
    addMenu(Insert(),L"手写公式…",[this]{show(Page::Ink);});
    addMenu(Tools(),L"识别图片或手写公式…",[this]{show(Page::Ink);});
    addMenu(Tools(),L"识别所选图片中的文字…",[this]{
        if(text(selected(),"kind")!="image"){error(L"请先导入并选中一张图片。");return;}
        recognize(false);
    });
    addMenu(Tools(),L"查看识别原始结果…",[this]{readEvidence();});
}
void MainWindow::resetInk() {
    if(!ink.empty() && MessageBoxW(hwnd,L"清空手写区？已录入工作表的内容将保留。",L"Axiom",MB_OKCANCEL|MB_ICONQUESTION)!=IDOK) return;
    cancelInkRequests(); inkSession.cleared();
    ink.clear();inkDirty=false;imageBlock.clear(); PictureImage().Source(nullptr);penDown=false;
    CanvasImage().ReleasePointerCaptures();
    paintInk();
}
bool MainWindow::preserveInk() {
    if(!inkDirty || ink.empty()) return true;
    auto choice=MessageBoxW(hwnd,L"当前文档还有未保存的原始笔迹。是否先导出笔迹？\n\n“是”保存后继续，“否”放弃这些笔迹，“取消”留在当前文档。",
        L"Axiom",MB_YESNOCANCEL|MB_DEFBUTTON3|MB_ICONWARNING);
    if(choice==IDCANCEL) return false;
    // This also runs from AppWindow.Closing, outside safe()'s normal command
    // wrapper. A failed export must cancel the close/switch, not escape the
    // event handler while the only copy of the pen draft is still in memory.
    if(choice==IDYES) {safe([this]{saveInk();});return !inkDirty;}
    return choice==IDNO;
}
void MainWindow::cancelInkRequests() {
    inkSession.cancelRequests();
    recognizing=false;
    if(inkReviewDialog) {inkReviewDialog.Hide();inkReviewDialog=nullptr;}
    paintInk();
}
void MainWindow::documentInkChanged() {
    cancelInkRequests(); inkSession.documentChanged();
    ink.clear(); inkDirty=false; penDown=false; imageBlock.clear();
    CanvasImage().ReleasePointerCaptures();
    PictureImage().Source(nullptr);
    paintInk();
}
void MainWindow::recognitionFinished(uint64_t generation) {
    if(generation!=inkSession.requestGeneration()) return;
    recognizing=false; paintInk();
}
void MainWindow::beginInk(input::PointerRoutedEventArgs const& e) {
    if (penDown || recognizing || !imageBlock.empty()) return;
    auto current=e.GetCurrentPoint(CanvasImage());
    if(current.Properties().IsRightButtonPressed()) return;
    if(current.Properties().IsEraser()) {
        auto pos=current.Position();
        auto touchesPen=[&](Stroke const& line){
            return std::any_of(line.points.begin(),line.points.end(),[&](Sample const& sample) {
                return std::hypot(sample.x-pos.X,sample.y-pos.Y)<14;
            });
        };
        auto found=std::find_if(ink.rbegin(),ink.rend(),touchesPen);
        if(found!=ink.rend()) {ink.erase(std::next(found).base());inkSession.edited();inkDirty=!ink.empty();paintInk();}
        return;
    }
    if (ink.size()>=10000) {status(L"已达到单次书写的笔画数量上限。");return;}
    contact=current.PointerId();
    penStart=current.Timestamp();
    penDown=CanvasImage().CapturePointer(e.Pointer());
    if(!penDown) return;
    auto pos=current.Position();
    auto force=std::clamp(current.Properties().Pressure(),0.f,1.f);
    inkDirty=true;
    inkSession.edited();
    ink.push_back({strokeID(),{{pos.X,pos.Y,0,force}}});
    e.Handled(true);paintInk();
}
void MainWindow::appendInk(input::PointerRoutedEventArgs const& e,bool finalPoint) {
    if(!penDown || e.Pointer().PointerId()!=contact || ink.empty()) return;
    auto samples=e.GetIntermediatePoints(CanvasImage());
    auto& points=ink.back().points;
    for(auto index=samples.Size();index>0;--index) {
        auto p=samples.GetAt(index-1);
        auto coords=p.Position();
        if(p.Timestamp()<penStart) continue;
        auto seconds=double(p.Timestamp()-penStart)/1000000.;
        if(seconds<points.back().time || (coords.X==points.back().x && coords.Y==points.back().y)) continue;
        if(points.size()>=200000) break;
        points.push_back({coords.X,coords.Y,seconds,std::clamp(p.Properties().Pressure(),0.f,1.f)});
        inkSession.edited();
    }
    if(finalPoint) {penDown=false;CanvasImage().ReleasePointerCapture(e.Pointer());}
    e.Handled(true);paintInk();
}
Json MainWindow::drawingData() {
    Json lines=Json::array();
    for(auto const& stroke:ink) {
        Json points=Json::array();
        for(auto const& p:stroke.points) points.push_back({{"x",p.x},{"y",p.y},{"time",p.time},{"force",p.pressure}});
        lines.push_back({{"id",stroke.id},{"points",std::move(points)}});
    }
    return {{"schemaVersion",1},{"coordinateUnit","points"},{"origin","topLeft"},{"strokes",std::move(lines)}};
}
void MainWindow::paintInk() {
    if(page!=Page::Ink) return;
    bool image=!imageBlock.empty();
    PicturePanel().Visibility(image?V::Visible:V::Collapsed);
    CanvasImage().Visibility(image?V::Collapsed:V::Visible);
    InkUndo().IsEnabled(!image && !ink.empty() && !recognizing);
    InkReset().IsEnabled(!recognizing); Picture().IsEnabled(!recognizing);
    ReadPicture().IsEnabled((image || !ink.empty()) && !recognizing);
    AnalysisHeading().Text(image?L"本地图片":L"手写区");
    Inspect().Content(box_value(hstring(image?L"识别文字":L"导出笔迹")));
    Inspect().IsEnabled(!recognizing && (image || !ink.empty()));
    if(recognizing) Readout().Text(L"本机识别中，请稍候…");
    else if(image) Readout().Text(L"请使用只含一个公式的图片");
    else if(ink.empty()) Readout().Text(L"用笔、手指或鼠标写下一个公式");
    else Readout().Text(std::to_wstring(ink.size())+L" 笔   ·   识别后可以校正");
    if(image) return;
    auto w=static_cast<float>(Viewport().ActualWidth()),h=static_cast<float>(Viewport().ActualHeight());
    if(w<2 || h<2) return;
    studio::Surface surface(w,h,raster(),theme());
    for(auto const& stroke:ink) {
        std::optional<Sample> previous;
        for(auto const& p:stroke.points) {
            float r=.9f+.65f*p.pressure;
            if(previous) surface.line({previous->x,previous->y},{p.x,p.y},surface.theme.foreground,r+.9f+.65f*previous->pressure);
            surface.dot({p.x,p.y},r,surface.theme.foreground);
            previous=p;
        }
    }
    CanvasImage().Source(surface.image());
    Auto::SetName(CanvasImage(),L"手写区，"+std::to_wstring(ink.size())+L" 笔");
}
void MainWindow::saveInk() {
    if(ink.empty()) return;
    auto path=choose(true,L"json",L"手写公式.strokes.json");
    if(path.empty())return;
    if(_wcsicmp(path.extension().c_str(),L".json")!=0) {error(L"请保存为 .json 文件。");return;}
    auto source=drawingData().dump(2);
    studio::atomicWrite(path,source.data(),source.size());
    inkDirty=false;
    status(L"笔迹已保存到 "+path.wstring());
}
void MainWindow::importHere(Path const& file) {
    if(!discard())return;
    request({{"op","import"},{"path",to_string(file.wstring())}},true,[this](Json const&){
        if(text(selected(),"kind")=="image") originalImage();
        else if(text(selected(),"kind")=="table") show(Page::Statistics);
    });
}
fire_and_forget MainWindow::dropped(ux::DragEventArgs event) {
    auto lifetime=get_strong();
    auto pending=event.GetDeferral();
    event.Handled(true);
    try {
        auto data=event.DataView();
        if(data.Contains(winrt::Windows::ApplicationModel::DataTransfer::StandardDataFormats::StorageItems())) {
            auto items=co_await data.GetStorageItemsAsync();
            for(auto const& entry:items) {
                if(!entry.IsOfType(Windows::Storage::StorageItemTypes::File)) continue;
                auto path=Path(entry.Path().c_str());
                if(path.empty())continue;
                if(!_wcsicmp(path.extension().c_str(),L".axiom")) studio::newWindow(path);
                else importHere(path);
            }
        }
    } catch(hresult_error const& e) {if(active)error(std::wstring(e.message()));}
      catch(std::exception const& e){if(active)error(std::wstring(to_hstring(e.what())));}
    pending.Complete();
}
void MainWindow::originalImage(bool readText) {
    auto id=editing;
    if(text(selected(),"kind")!="image") return;
    auto ticket=inkSession.picture(id);
    request({{"op","asset"},{"id",id}},false,[this,id,ticket,readText](Json const& asset){
        if(id!=editing || !inkSession.current(ticket)) return;
        auto mime=text(asset,"mimeType");
        if(mime!="image/png" && mime!="image/jpeg" && mime!="image/tiff") {
            status(L"附件原件已保留。当前图片识别支持 PNG、JPEG 和 TIFF。");return;
        }
        displayPicture(text(asset,"data"),id,ticket,readText);
    });
}
fire_and_forget MainWindow::displayPicture(std::string bytes,std::string id,studio::InkPictureTicket ticket,bool readText) {
    auto lifetime=get_strong();
    try {
        using namespace Windows::Storage::Streams;
        InMemoryRandomAccessStream stream;
        auto buffer=Windows::Security::Cryptography::CryptographicBuffer::DecodeFromBase64String(to_hstring(bytes));
        co_await stream.WriteAsync(buffer);
        stream.Seek(0);
        ux::Media::Imaging::BitmapImage image;
        image.DecodePixelWidth(2048);
        co_await image.SetSourceAsync(stream);
        if(!active || id!=editing || !inkSession.current(ticket)) co_return;
        imageBlock=id;
        PictureImage().Source(image);
        show(Page::Ink);
        if(readText) recognize(false);
    }catch(hresult_error const& e){ if(active && inkSession.current(ticket))error(std::wstring(e.message())); }
}
void MainWindow::recognize(bool math) {
    if(recognizing || !discard()) return;
    auto selectedImage=text(selected(),"kind")=="image"?editing:std::string{};
    auto source=studio::recognitionSource(math,selectedImage,imageBlock,!ink.empty());
    if(source.kind==studio::InkSourceKind::none) {
        status(math?L"请先写下公式或选中要识别的图片。":L"请先选中要识别的图片。");return;
    }
    bool image=source.kind==studio::InkSourceKind::image;
    if(image && (source.image!=imageBlock || !PictureImage().Source())) {originalImage(!math);return;}
    InkReview snapshot{inkSession.recognize(image?source.image:std::string{}),
        image?Json{}:drawingData(),image?PictureImage().Source():CanvasImage().Source()};
    Json arguments={{"imageMode",math?"formula":"text"}};
    if(!image) arguments["drawing"]=snapshot.drawing;
    Json command={{"op","recognize"},{"arguments",std::move(arguments)},{"asset",image}};
    if(image) command["id"]=snapshot.ticket.image;
    recognizing=true;paintInk();
    status(L"正在本机识别，请检查返回的内容。");
    request(std::move(command),false,[this,snapshot=std::move(snapshot)](Json const& result){
        if(!inkSession.current(snapshot.ticket)) return;
        recognitionFinished(snapshot.ticket.request);
        review(result,snapshot);
    });
}
fire_and_forget MainWindow::review(Json observation,InkReview snapshot) {
    auto lifetime=get_strong();
    try {
        if(!active || !inkSession.current(snapshot.ticket)) co_return;
        auto raw=to_hstring(text(observation,"text"));
        auto const& formula=member(observation,"formula");
        bool math=!formula.is_null();
        bool partial=math && (!flag(formula,"isComplete") || flag(formula,"requiresRegionSelection"));
        ui::ContentDialog box;
        box.XamlRoot(Root().XamlRoot()); box.RequestedTheme(Root().ActualTheme());
        box.Title(box_value(hstring(math?L"核对识别出的公式":L"核对文字")));
        box.PrimaryButtonText(L"添加到工作表"); box.CloseButtonText(L"取消");
        ui::StackPanel form;form.Spacing(9);
        ui::Image original;
        original.Source(snapshot.original);
        original.MaxHeight(135); original.Stretch(ux::Media::Stretch::Uniform);
        Auto::SetName(original,L"识别原件");
        Auto::SetAutomationId(original,L"RecognitionOriginal");
        form.Children().Append(original);
        ui::TextBlock source;
        source.Text(to_hstring(text(observation,"source")+" · "+text(observation,"engineVersion")));
        source.FontSize(12);source.Opacity(.76);source.TextWrapping(ux::TextWrapping::Wrap);
        form.Children().Append(source);
        ui::TextBlock hint;
        hint.Text(partial?L"识别不完整或有多个区域，请选择并校正一个公式。":
                  L"请与原件逐项核对。确认后，原始结果和你的校正将一同保存在文档中。");
        hint.TextWrapping(ux::TextWrapping::Wrap);
        form.Children().Append(hint);
        ui::TextBox corrected;
        corrected.Text(raw);corrected.TextWrapping(ux::TextWrapping::Wrap);
        corrected.MaxHeight(144);corrected.AcceptsReturn(!math);corrected.IsSpellCheckEnabled(false);
        Auto::SetName(corrected,L"校正识别结果"); Auto::SetAutomationId(corrected,L"RecognitionCorrection");
        form.Children().Append(corrected);
        ui::ComboBox target;
        for(auto title:{L"算式",L"二维图形",L"三维曲面",L"笔记"})target.Items().Append(box_value(hstring(title)));
        target.SelectedIndex(math?0:3);target.HorizontalAlignment(ux::HorizontalAlignment::Stretch);
        Auto::SetName(target,L"将结果添加为"); form.Children().Append(target);
        // Keep the correction field and target reachable in a compact window
        // and with text scaling. ContentDialog owns its fixed action buttons.
        ui::ScrollViewer scroller;
        scroller.MaxHeight(std::max(140.,Root().ActualHeight()*.56));
        scroller.VerticalScrollBarVisibility(ui::ScrollBarVisibility::Auto);
        scroller.HorizontalScrollBarVisibility(ui::ScrollBarVisibility::Disabled);
        scroller.Content(form); box.Content(scroller);
        inkReviewDialog=box;
        auto decision=co_await box.ShowAsync();
        if(!active || !inkSession.current(snapshot.ticket)) co_return;
        inkReviewDialog=nullptr;
        if(decision!=ui::ContentDialogResult::Primary) co_return;
        auto value=to_string(corrected.Text());
        std::array<std::string,4> choices={"expression","plot2D","plot3D","note"};
        auto kind=choices.at(target.SelectedIndex());
        if (value.empty() || (partial && corrected.Text()==raw)) {
            error(L"请先核对并校正不完整的识别结果。");co_return;
        }
        // Recognition can finish long after the user has begun another input.
        // Confirmation applies to this captured original, not to discarding a
        // newer editor draft or an Apply that still awaits its acknowledgement.
        bool keepEditor=drafting || draftCommits.pending();
        request({{"op","adopt"},{"recognitionID",text(observation,"recognitionID")},{"kind",kind},
                 {"source",value},{"reviewed",true}},!keepEditor,[this,kind,keepEditor,ticket=snapshot.ticket](Json const&){
            if(!inkSession.current(ticket)) return;
            if(ticket.image.empty() && inkSession.unchanged(ticket)) inkDirty=false;
            show(kind=="plot3D"?Page::Space:kind=="plot2D"?Page::Plane:Page::Calculate);
            status(keepEditor?L"已添加识别结果并保留当前输入草稿。原始识别结果可在工具菜单查看。":
                L"已保留原始识别结果。可在工具菜单查看。");
        });
    } catch(hresult_error const& e){if(active && inkSession.current(snapshot.ticket))error(std::wstring(e.message()));}
      catch(std::exception const& e){if(active && inkSession.current(snapshot.ticket))error(std::wstring(to_hstring(e.what())));}
}
void MainWindow::readEvidence() {
    if(!selected().contains("assetName")) {status(L"当前行没有识别记录。");return;}
    auto id=editing;
    auto document=inkSession.documentGeneration();
    request({{"op","asset"},{"id",id}},false,[this,id,document](Json const& asset){
        if(id!=editing || document!=inkSession.documentGeneration()) return;
        if(text(asset,"mimeType")!="application/vnd.axiom.recognition+json") {originalImage();return;}
        auto bytes=Windows::Security::Cryptography::CryptographicBuffer::DecodeFromBase64String(to_hstring(text(asset,"data")));
        auto evidence=Json::parse(bytes.data(),bytes.data()+bytes.Length());
        auto const& raw=member(evidence,"sourceResult");
        std::string report=text(raw,"source")+"\n"+text(raw,"engineVersion")+
            "\n\n原始结果\n"+text(raw,"text")+"\n\n首次校正\n"+text(evidence,"reviewedSource");
        if(raw.contains("sourceDrawing")) report+="\n\n笔画数  "+std::to_string(raw["sourceDrawing"]["strokes"].size());
        info(L"识别记录",std::wstring(to_hstring(report)));
    });
}
}
