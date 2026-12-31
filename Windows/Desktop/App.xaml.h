#pragma once
#include "App.xaml.g.h"

namespace winrt::Axiom::implementation {
struct App : AppT<App> {
    App();
    void OnLaunched(Microsoft::UI::Xaml::LaunchActivatedEventArgs const&);
    Microsoft::UI::Xaml::Window window{nullptr};
};
}
