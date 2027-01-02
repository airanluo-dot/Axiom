#pragma once
#include "MainWindow.g.h"
#include "Drawing.h"
#include "DraftCoordinator.h"
#include "InkSession.h"

namespace winrt::Axiom::implementation {
namespace ux = winrt::Microsoft::UI::Xaml;
namespace ui = winrt::Microsoft::UI::Xaml::Controls;
namespace input = winrt::Microsoft::UI::Xaml::Input;
using studio::Json;
using studio::Path;

struct MainWindow : MainWindowT<MainWindow> {
    MainWindow();

private:
    std::unique_ptr<studio::Engine> engine;
    studio::Reply last;
    studio::Graph graph;
    HWND hwnd = nullptr;
    enum class Page { Calculate, Plane, Space, Geometry, Statistics, Ink };
    Page page = Page::Plane;
    std::vector<ui::Primitives::ToggleButton> modes;
    std::vector<std::pair<std::string,std::wstring>> kinds;
    std::string editing, initialKind, geometryOwner;
    std::wstring initialSource;
    uint64_t editSerial = 0;
    uint64_t editorEpoch = 0, documentEpoch = 0, engineEpoch = 0;
    uint64_t closeIntent = 0, closeInkRevision = 0;
    studio::DraftCoordinator draftCommits;
    Json recoveryDocument;
    int outstanding = 0;
    bool updating = false, drafting = false, ime = false, acceptingClose = false;
    bool dragging = false, narrow = false, active = true;
    bool compactEditor = true;
    bool preserveRecovery = false, engineFaultReported = false;
    struct Sample { float x=0,y=0; double time=0; float pressure=.5f; };
    struct Stroke { std::string id; std::vector<Sample> points; };
    std::vector<Stroke> ink;
    std::string imageBlock;
    uint32_t contact=0;
    uint64_t penStart=0;
    bool penDown=false, recognizing=false, inkDirty=false;
    studio::InkSession inkSession;
    using InkReview = studio::InkReviewSnapshot<Json,ux::Media::ImageSource>;
    ui::ContentDialog inkReviewDialog{nullptr};
    void inkEvents();
    void beginInk(input::PointerRoutedEventArgs const&);
    void appendInk(input::PointerRoutedEventArgs const&,bool finalPoint);
    void paintInk();
    void resetInk();
    void saveInk();
    Json drawingData();
    void recognize(bool formula=true);
    bool preserveInk();
    void cancelInkRequests();
    void documentInkChanged();
    void recognitionFinished(uint64_t generation);
    void originalImage(bool readText=false);
    void importHere(Path const& file);
    winrt::fire_and_forget displayPicture(std::string bytes,std::string id,studio::InkPictureTicket ticket,bool readText=false);
    winrt::fire_and_forget review(Json recognition,InkReview snapshot);
    winrt::fire_and_forget dropped(ux::DragEventArgs event);
    void readEvidence();
    void titleColors();
    studio::Point anchor{};
    studio::Bounds anchored{};
    std::optional<studio::Hit> captured;
    ux::DispatcherTimer previewTimer{nullptr}, playTimer{nullptr}, resizeTimer{nullptr};
    Json const& state() const;
    Json const& selected() const;
    float raster();
    studio::Theme theme();
    ux::DispatcherTimer recoveryTimer{nullptr};
    Path recoveryPath;
    std::string recoveryRevision;
    std::filesystem::file_time_type recoveryTime{};
    std::vector<std::pair<Path,std::filesystem::file_time_type>> retainedRecoveryCopies;
    bool checkingUpdates=false,betaUpdates=AXIOM_PRERELEASE;
    void preferenceChanged(wchar_t const*,DWORD);
    void storage();
    void scheduleRecovery();
    void checkpoint();
    bool retainRecovery();
    void retainRecoverySource();
    bool cancelWork();
    void restartEngine();
    void clearRecovery();
    void recover();
    winrt::fire_and_forget checkUpdates();
    void initialize();
    void controls();
    void menus();
    void keys();
    void gestures();
    void layout();
    void show(Page value);
    void mathMenus();
    winrt::fire_and_forget report(std::wstring title,std::wstring explanation,bool allowNote);
    void tool(std::string name);
    void render();
    void display();
    void updateDraft();
    void editor(Json const& row);
    void load(Json const& state, bool replaceEditor);
    void add(std::string kind);
    void insert(std::wstring const& fragment, int back, int count = 0);
    void apply(bool next = false, std::function<void()> done = {});
    void applyTarget(bool next, studio::DraftCoordinator::Action done = {});
    studio::DraftSnapshot currentDraft();
    void afterDraft(std::function<void()> action);
    void afterDraft(studio::DraftCoordinator::Action action);
    bool checkTableDraft(studio::DraftSnapshot const& draft);
    void tableDraft(std::function<void(studio::DraftSnapshot const&, Json const&)> done);
    void request(Json request,bool replaceEditor=true,std::function<void(Json const&)> done={},std::function<void()> failed={});
    void launch(Path const& path = {}, bool example=false, bool recoveredFile=false);
    void example(std::wstring const& name);
    void open(bool append=false);
    void save(bool as=false,bool close=false);
    void exportAs(std::wstring extension);
    void exportTarget(std::wstring extension, std::string id);
    void error(std::wstring const& message);
    void info(std::wstring const& title,std::wstring const& detail);
    void settings(bool bounds);
    void search();
    void zoom(float x,float y,double factor);
    void history(bool redo);
    void select(std::string const& id);
    void refreshPreview();
    void details();
    void status(std::wstring const& message);
    void setTitle();
    void setTheme(ux::ElementTheme value);
    void safe(std::function<void()> const& action);
    bool discard();
    Path choose(bool save,std::wstring extension=L"axiom",std::wstring name=L"");
    ui::MenuFlyout context(std::string const& id);
    ui::MenuFlyoutItem item(std::wstring const& title, std::function<void()> action, std::wstring const& key=L"");
    void addMenu(ui::MenuBarItem const& menu,std::wstring const& title,std::function<void()> action,std::wstring const& key=L"");
    void shortcut(Windows::System::VirtualKey key, Windows::System::VirtualKeyModifiers mods,std::function<void()> action);
    void showToolResult(std::string const& tool,Json const& result);
    winrt::fire_and_forget dialog(std::wstring title, std::vector<std::pair<std::wstring,std::wstring>> fields,
                std::function<void(std::vector<std::wstring> const&)> action);
};
}
namespace winrt::Axiom::factory_implementation {
struct MainWindow : MainWindowT<MainWindow,implementation::MainWindow> {};
}
