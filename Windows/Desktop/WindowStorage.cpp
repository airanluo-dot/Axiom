#include "pch.h"
#include "MainWindow.xaml.h"
#include "AtomicFile.h"
#include <shlobj.h>
#include <winrt/Windows.Web.Http.h>
#include <winrt/Windows.Web.Http.Filters.h>
#include <winrt/Windows.Web.Http.Headers.h>

namespace winrt::Axiom::implementation {
namespace {
using namespace std::chrono_literals;
DWORD preference(wchar_t const* key,DWORD fallback) {
    DWORD value=0,size=sizeof(value);
    return RegGetValueW(HKEY_CURRENT_USER,L"Software\\Axiom\\Desktop",key,RRF_RT_REG_DWORD,
                        nullptr,&value,&size)==ERROR_SUCCESS?value:fallback;
}
Path recoveryFolder() {
    PWSTR base=nullptr;
    check_hresult(SHGetKnownFolderPath(FOLDERID_LocalAppData,KF_FLAG_DEFAULT,nullptr,&base));
    Path root(base);CoTaskMemFree(base);
    return root/L"Axiom"/L"Recovery";
}
Path recoveryName() {
    GUID guid{};
    check_hresult(CoCreateGuid(&guid));
    wchar_t id[40]{};
    if(StringFromGUID2(guid,id,40)!=39) throw hresult_error(E_FAIL);
    return recoveryFolder()/(L"Axiom-"+std::wstring(id+1,36)+L".axiom");
}
std::string identifier() {
    GUID guid{}; check_hresult(CoCreateGuid(&guid)); wchar_t id[40]{};
    if(StringFromGUID2(guid,id,40)!=39) throw hresult_error(E_FAIL);
    return to_string(std::wstring(id+1,36));
}
Json emptyRecovery() {
    return {{"schemaVersion",1},{"id",identifier()},{"revision",identifier()},{"title","未命名"},{"mode","learning"},
        {"variables",Json::object()},{"blocks",Json::array()},
        {"settings",{{"angleMode","radians"},{"precision",15},{"xMin",-10},{"xMax",10},
            {"yMin",-10},{"yMax",10},{"zMin",-10},{"zMax",10},{"showGrid",true}}}};
}
}

void MainWindow::preferenceChanged(wchar_t const* key,DWORD value) {
    auto error=RegSetKeyValueW(HKEY_CURRENT_USER,L"Software\\Axiom\\Desktop",key,REG_DWORD,&value,sizeof(value));
    if(error!=ERROR_SUCCESS) status(L"无法保存此账户的偏好设置。");
}

void MainWindow::storage() {
    auto themeSetting=preference(L"Theme",0);
    if(themeSetting<=2) Root().RequestedTheme(static_cast<ux::ElementTheme>(themeSetting));
    betaUpdates=preference(L"BetaUpdates",AXIOM_PRERELEASE)!=0;
    titleColors();
    recoveryTimer=ux::DispatcherTimer();
    recoveryTimer.Interval(std::chrono::milliseconds(1900));
    recoveryTimer.Tick([this](auto&&,auto&&) {
        recoveryTimer.Stop();
        safe([this]{ checkpoint(); });
    });
    addMenu(Files(),L"打开自动恢复副本…",[this]{recover();});
    addMenu(Files(),L"取消当前计算并保留草稿",[this]{cancelWork();});
    addMenu(Files(),L"重启计算进程并恢复草稿",[this]{restartEngine();});
    addMenu(HelpMenu(),L"检查 Windows 更新…",[this]{checkUpdates();});
    addMenu(HelpMenu(),L"更新渠道…",[this] {
        auto selected=MessageBoxW(hwnd,betaUpdates?
            L"当前接收 Beta 和正式版。要改为只接收正式版吗？":
            L"当前只接收正式版。要同时接收 Beta 试用版吗？",L"Axiom",MB_ICONQUESTION|MB_YESNO|MB_DEFBUTTON2);
        if(selected==IDYES) {
            betaUpdates=!betaUpdates; preferenceChanged(L"BetaUpdates",betaUpdates?1:0);
            status(betaUpdates?L"更新渠道 · Beta 和正式版":L"更新渠道 · 正式版");
        }
    });
}

void MainWindow::scheduleRecovery() {
    if(!recoveryTimer || !active) return;
    if(!drafting && !studio::flag(state(),"dirty")) {
        // load(saveReply) runs before the save completion callback. Other
        // accepted requests can still be waiting behind that older snapshot.
        if(!preserveRecovery && outstanding==0 && !draftCommits.pending() && !inkDirty && !penDown && !dragging && !ime)
            clearRecovery();
        return;
    }
    if(!recoveryTimer.IsEnabled()) recoveryTimer.Start();
}
void MainWindow::checkpoint() {
    if(!last || !active || (!drafting && !studio::flag(state(),"dirty"))) return;
    if(ime) {recoveryTimer.Start();return;}
    retainRecovery();
}
bool MainWindow::retainRecovery() {
    // The complete document comes from the last successful engine receipt,
    // including assets and fields the window does not interpret. Never rebuild
    // it from lossy presentation rows, and never wait behind a hung pipe.
    try {
        if(recoveryDocument.is_null()) recoveryDocument=emptyRecovery();
        Json copy=recoveryDocument;
        if(drafting) {
            auto note=Json{{"id",identifier()},{"kind","note"},{"title","草稿 · 未应用"},
                {"source",to_string(Source().Text())},{"enabled",true},
                {"style",{{"color","#0078D4"},{"lineWidth",2.6},{"opacity",1}}}};
            copy["blocks"].push_back(std::move(note));
        }
        copy["revision"]=identifier();
        if(recoveryPath.empty()) {
            std::filesystem::create_directories(recoveryFolder());
            recoveryPath=recoveryName();
        } else if(!recoveryRevision.empty()) {
            std::error_code ec;
            if(std::filesystem::last_write_time(recoveryPath,ec)!=recoveryTime || ec) {
                // Preserve an externally changed recovery copy and use a new name.
                recoveryPath=recoveryName(); recoveryRevision.clear();
            }
        }
        auto bytes=copy.dump(2)+"\n";
        studio::atomicWrite(recoveryPath,bytes.data(),bytes.size());
        recoveryRevision=studio::text(copy,"revision");
        recoveryTime=std::filesystem::last_write_time(recoveryPath);
        studio::diagnose("Recovery checkpoint created without engine wait");
        return true;
    } catch(std::exception const& error) {
        status(L"未能写入恢复副本；当前草稿仍保留在窗口中。"+std::wstring(to_hstring(error.what())));
        return false;
    } catch(hresult_error const& error) {
        status(L"未能写入恢复副本；当前草稿仍保留在窗口中。"+std::wstring(error.message()));
        return false;
    }
}
bool MainWindow::cancelWork() {
    if(!retainRecovery()) return false;
    preserveRecovery=true;
    engineFaultReported=true;
    cancelInkRequests(); draftCommits.cancel();
    ++engineEpoch;
    if(engine) engine->cancel();
    outstanding=0; Busy().Visibility(ux::Visibility::Collapsed);
    CanvasImage().IsHitTestVisible(true);
    previewTimer.Stop(); playTimer.Stop();
    status(L"已取消计算并保留草稿。未确认的操作不会自动重放；可在“文件”中重启计算进程。");
    return true;
}
void MainWindow::restartEngine() {
    if(!cancelWork()) return;
    engine.reset();
    engine=std::make_unique<studio::Engine>(DispatcherQueue());
    engineFaultReported=false;
    ++documentEpoch;
    request({{"op","restore"},{"document",recoveryDocument},{"discard",true}},false,[this](Json const&) {
        // The confirmed document preserves block IDs. Keep the live editor in
        // place: the user may have typed or started another row while restoring.
        // In particular, never copy a captured pre-restart Text back into it.
        updateDraft(); display();
        status(L"已从最近确认的文档恢复，当前草稿已保留。请保存为新的 .axiom 文件；未确认的写入没有重放。");
    });
}
void MainWindow::retainRecoverySource() {
    if(recoveryTimer) recoveryTimer.Stop();
    // Opening this window's recovery copy must not delete it or let the next
    // autosave rewrite it. Future checkpoints use a fresh name; the retained
    // originals are only cleaned after saving or explicitly discarding work.
    if(!recoveryPath.empty() && !recoveryRevision.empty())
        retainedRecoveryCopies.emplace_back(recoveryPath,recoveryTime);
    recoveryPath.clear(); recoveryRevision.clear();
    preserveRecovery=true;
}
void MainWindow::clearRecovery() {
    if(recoveryTimer)recoveryTimer.Stop();
    auto removeOwnedCopy=[](Path const& path,std::filesystem::file_time_type time) {
        // Only remove the transient file created by this particular window.
        // Preserve it if another program has changed it since the last write.
        std::error_code ec;
        if(std::filesystem::last_write_time(path,ec)==time && !ec && std::filesystem::remove(path,ec)) {
            Path guard=path;
            guard+=L".lock";
            std::filesystem::remove(guard,ec);
        }
    };
    if(!recoveryPath.empty() && !recoveryRevision.empty()) removeOwnedCopy(recoveryPath,recoveryTime);
    for(auto const& [path,time]:retainedRecoveryCopies) removeOwnedCopy(path,time);
    retainedRecoveryCopies.clear();
    recoveryPath.clear(); recoveryRevision.clear();
}
void MainWindow::recover() {
    Path root=recoveryFolder();
    if(!std::filesystem::is_directory(root)){status(L"当前账户没有自动恢复副本。");return;}
    com_ptr<IFileOpenDialog> chooser;
    check_hresult(CoCreateInstance(CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(chooser.put())));
    com_ptr<IShellItem> folder;
    check_hresult(SHCreateItemFromParsingName(root.c_str(),nullptr,IID_PPV_ARGS(folder.put())));
    check_hresult(chooser->SetFolder(folder.get()));
    chooser->SetTitle(L"打开自动恢复副本");
    COMDLG_FILTERSPEC files[]={{L"Axiom 恢复副本",L"*.axiom"}};
    check_hresult(chooser->SetFileTypes(1,files));
    auto result=chooser->Show(hwnd);
    if(result==HRESULT_FROM_WIN32(ERROR_CANCELLED))return;
    check_hresult(result);
    com_ptr<IShellItem> value;
    check_hresult(chooser->GetResult(value.put()));
    PWSTR path=nullptr;
    check_hresult(value->GetDisplayName(SIGDN_FILESYSPATH,&path));
    Path selected(path);CoTaskMemFree(path);
    launch(selected,false,true);
}

fire_and_forget MainWindow::checkUpdates() {
    if(checkingUpdates)co_return;
    auto lifetime=get_strong();
    checkingUpdates=true;
    try {
        namespace http=Windows::Web::Http;
        http::Filters::HttpBaseProtocolFilter filter;
        filter.AllowAutoRedirect(false);
        filter.AllowUI(false);
        filter.CookieUsageBehavior(http::Filters::HttpCookieUsageBehavior::NoCookies);
        http::HttpClient client(filter);
        client.DefaultRequestHeaders().TryAppendWithoutValidation(L"User-Agent",L"Axiom-Windows/" AXIOM_VERSION);
        status(L"正在向 GitHub 查询 Windows 发行记录…");
        Json releases=Json::array();
        for(int page=1;page<=100;++page) {
            auto url=L"https://api.github.com/repos/airanluo-dot/Axiom/releases?per_page=100&page="+std::to_wstring(page);
            auto body=co_await client.GetStringAsync(Windows::Foundation::Uri(url));
            if(!active){checkingUpdates=false;co_return;}
            auto items=Json::parse(to_string(body));
            if(!items.is_array()) throw hresult_error(E_FAIL);
            for(auto const& item:items) {
                if(!item.contains("tag_name") || !item.contains("draft") || !item.contains("prerelease") || !item.contains("html_url")) continue;
                releases.push_back({{"tag_name",item["tag_name"]},{"draft",item["draft"]},
                                    {"prerelease",item["prerelease"]},{"html_url",item["html_url"]}});
            }
            if(items.size()<100) break;
            if(page==100) throw hresult_error(E_FAIL);
        }
        request({{"op","updates"},{"channel",betaUpdates?"beta":"stable"},{"releases",std::move(releases)}},false,
            [this](Json const& result) {
                auto tag=studio::text(result,"tag"),url=studio::text(result,"url");
                if(tag.empty() || !tag.starts_with("windows-v") || url!="https://github.com/airanluo-dot/Axiom/releases/tag/"+tag) {
                    status(L"当前渠道没有更高版本。");return;
                }
                auto label=std::wstring(to_hstring(tag));
                status(L"有新版本 · "+label);
                auto choice=MessageBoxW(hwnd,(L"发现 "+label+L"。在默认浏览器中打开 GitHub 发行页面？").c_str(),
                    L"Axiom",MB_YESNO|MB_ICONQUESTION);
                if(choice==IDYES) ShellExecuteW(hwnd,L"open",to_hstring(url).c_str(),nullptr,nullptr,SW_SHOWNORMAL);
            });
    } catch(...) { if(active)status(L"未能获取发行记录。离线计算和文件操作不受影响。"); }
    checkingUpdates=false;
}
}
