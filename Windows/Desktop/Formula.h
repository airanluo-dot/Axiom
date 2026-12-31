#pragma once
#include "Drawing.h"

namespace studio {
/// Draw the structure that the shared Swift parser produced. No expression
/// evaluation, local operator parsing, or rewriting of editable source.
winrt::Microsoft::UI::Xaml::Controls::Image formula(Json const& ast, std::wstring const& accessible,
    float size, float maxWidth, float rasterScale, Theme const& theme);
}
