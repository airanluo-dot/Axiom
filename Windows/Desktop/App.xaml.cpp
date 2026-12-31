#include "pch.h"
#include "App.xaml.h"
#include "MainWindow.xaml.h"

namespace winrt::Axiom::implementation {
App::App() {
    InitializeComponent();
    UnhandledException([](auto&&, Microsoft::UI::Xaml::UnhandledExceptionEventArgs const& e) {
        studio::diagnose("Unhandled XAML error: " + to_string(e.Message()));
    });
}
void App::OnLaunched(Microsoft::UI::Xaml::LaunchActivatedEventArgs const&) {
    try {
        studio::diagnose("OnLaunched");
        window = make<MainWindow>();
        window.Activate();
    } catch (hresult_error const& error) {
        studio::diagnose(to_string(error.message()));
        MessageBoxW(nullptr, error.message().c_str(), L"Axiom", MB_ICONERROR);
        Exit();
    }
}
}
