#pragma once
#include "Drawing.h"
#include "FormulaLayout.h"

namespace studio {
/// Draw the structure that the shared Swift parser produced. No expression
/// evaluation, local operator parsing, or rewriting of editable source.
FormulaBox layoutFormula(Json const& ast,float em,float scale,Theme const& theme);
std::unique_ptr<Surface> typeset(Json const& ast,float em,float maxWidth,float scale,Theme const& theme);
#if !defined(AXIOM_RENDER_LIBRARY)
winrt::Microsoft::UI::Xaml::Controls::Image formula(Json const& ast, std::wstring const& accessible,
    float size, float maxWidth, float rasterScale, Theme const& theme);
#endif
}
