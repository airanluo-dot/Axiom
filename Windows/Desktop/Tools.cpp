#include "pch.h"
#include "MainWindow.xaml.h"
#include "Formula.h"
#include "NumberInput.h"

namespace winrt::Axiom::implementation {
using studio::text;
using studio::number;
using studio::member;
using studio::flag;
using studio::displayNumber;
namespace {
std::wstring wide(std::string const& str) { return std::wstring(to_hstring(str)); }
std::wstring label(Json const& j) {
    if(j.is_number())return wide(displayNumber(j.get<double>(),16));
    if(j.is_string())return wide(j.get<std::string>());
    if(j.is_boolean())return j.get<bool>()?L"是":L"否";
    if(j.is_array()) {
        std::wstring line;
        for(auto const& value:j) { if(!line.empty())line+=L",   ";line+=label(value); }
        return L"[ "+line+L" ]";
    }
    if(j.contains("exact") && j["exact"].is_object()) {
        auto const& scalar=j["exact"].at("_0");
        auto d=text(scalar,"denominator");
        return wide(text(scalar,"numerator")+(d=="1"?"":"/"+d));
    }
    if(j.contains("real") && j["real"].is_object())return label(j["real"].at("_0"));
    if(j.contains("real") && j.contains("imaginary")) {
        double a=number(j,"real"),b=number(j,"imaginary");
        auto plain=wide(displayNumber(a,15));
        return b==0?plain:plain+(b<0?L" − ":L" + ")+wide(displayNumber(std::abs(b),15))+L" i";
    }
    return wide(j.dump(2));
}
double numeric(std::wstring const& input) {
    return studio::parseNumber(to_string(input));
}
std::wstring solutionText(Json const& report) {
    std::wstring detail;
    auto status=text(report,"status");
    if(status=="finite") detail+=L"区间内的解\n";
    else if(status=="unique") detail+=L"唯一解\n";
    else if(status=="none") detail+=L"无解\n";
    else if(status=="infinite") detail+=L"无穷多解\n";
    else if(!status.empty())detail+=wide(status)+L"\n";
    if (report.contains("roots")) {
        auto const& roots=member(report,"roots"), exact=member(report,"exactRoots");
        if(exact.size()==roots.size() && !exact.empty()){
            for(auto const& r:exact)detail+=L"x = "+label(r)+L"\n";
        } else {
            for(auto const& r:roots) detail+=L"x ≈ "+label(r)+L"\n";
        }
    }
    if (report.contains("isComplete") && !flag(report,"isComplete"))
        detail+=L"只列出目前找到并验证的候选，搜索未证明已找全。\n";
    if (!member(report,"excludedPoints").empty()) detail+=L"排除点   "+label(report["excludedPoints"])+L"\n";
    return detail;
}
}

void MainWindow::tool(std::string name) {
    auto expression=to_string(Source().Text());
    if(expression.empty()) {Source().Focus(ux::FocusState::Programmatic);return;}
    if((name=="explain.differentiate" || name=="integrate") && expression.starts_with("y=")) expression.erase(0,2);
    if(text(state(),"mode")=="learning" && name=="solve") name="explain.solve";
    request({{"op","tool"},{"name",name},{"source",expression}},false,[this,name](Json const& result){showToolResult(name,result);});
}

bool MainWindow::checkTableDraft(studio::DraftSnapshot const& draft) {
    auto current=currentDraft();
    if(!draft.sameEditor(current) || !draft.sameInput(current) || draft.id!=current.id) {
        error(L"表格草稿或选择已改变，请重新打开工具。");
        return false;
    }
    return true;
}
void MainWindow::tableDraft(std::function<void(studio::DraftSnapshot const&,Json const&)> done) {
    auto draft=currentDraft();
    if(draft.kind!="table") {
        error(L"请先选择数据表。可在“文件”中导入 CSV 或 TSV，也可以插入数据表。");
        return;
    }
    // Decode the visible input with the same shared parser used by Apply.
    // Merely opening or cancelling a form must not commit the draft.
    request({{"op","tableDraft"},{"source",draft.source}},false,[this,draft,done=std::move(done)](Json const& table) {
        if(!checkTableDraft(draft)) return;
        if(member(table,"columns").empty()) {error(L"请先输入表格的列名和数据。");return;}
        done(draft,table);
    });
}

void MainWindow::mathMenus() {
    ui::MenuFlyoutSubItem calculus, dataMenu, algebra, matrix, inputs;
    calculus.Text(L"微积分与微分方程"); dataMenu.Text(L"统计与概率");
    algebra.Text(L"学习推导"); matrix.Text(L"矩阵与线性代数");inputs.Text(L"公式结构");
    for(auto [label,token,back]:std::vector<std::tuple<std::wstring,std::wstring,int>>{
        {L"分数",L"()/()",4},{L"根式",L"sqrt()",1},{L"上下标",L"a_1^()",1},{L"绝对值",L"abs()",1},
        {L"矩阵",L"matrix([[1,0],[0,1]])",12},{L"分段",L"{x<0:-x,x}",0},{L"区间限制",L"{0<x<1}",0}}) {
        inputs.Items().Append(item(label,[this,token,back]{insert(token,back);}));
    }
    Insert().Items().Append(inputs);
    for(auto [title,op]:std::vector<std::pair<std::wstring,std::string>>{
        {L"求值","evaluate"},{L"解方程","solve"},{L"化简","simplify"},{L"展开","expand"},{L"因式分解","factor"},
        {L"自然语言","natural"}}) addMenu(Tools(),title,[this,op]{tool(op);});
    for(auto [name,op]:std::vector<std::pair<std::wstring,std::string>>{
        {L"化简步骤","simplify"},{L"展开步骤","expand"},{L"因式分解步骤","factor"}}) {
        algebra.Items().Append(item(name,[this,op]{
            request({{"op","tool"},{"name","explain.algebra"},{"source",to_string(Source().Text())},{"arguments",{{"op",op}}}},false,
                [this](Json const& r){showToolResult("explain.algebra",r);});
        }));
    }
    algebra.Items().Append(item(L"解方程步骤",[this]{tool("explain.solve");}));
    calculus.Items().Append(item(L"求导与步骤",[this]{tool("explain.differentiate");}));
    calculus.Items().Append(item(L"不定积分",[this]{tool("integrate");}));
    for(auto [title,op]:std::vector<std::pair<std::wstring,std::string>>{
        {L"定积分…","integrate"},{L"极限…","limit.analyze"},{L"泰勒展开…","series"},{L"一阶微分方程…","ode"}}) {
        calculus.Items().Append(item(title,[this,title,op]{
            std::wstring given(Source().Text());
            if(given.starts_with(L"y="))given.erase(0,2);
            std::vector<std::pair<std::wstring,std::wstring>> fields{{op=="ode"?L"dy/dx = f(x,y)":L"f(x)",given}};
            if(op=="integrate") fields.insert(fields.end(),{{L"下限",L"0"},{L"上限",L"1"}});
            else if(op=="ode") fields.insert(fields.end(),{{L"起点 x₀",L"0"},{L"初值 y₀",L"1"},{L"终点 x",L"1"}});
            else {
                fields.emplace_back(L"展开点或趋近点",L"0");
                if(op=="series") fields.emplace_back(L"阶数（0–20）",L"5");
            }
            dialog(title,fields,[this,op](auto const& f) {
                Json args;
                if(op=="integrate") args={{"lower",numeric(f[1])},{"upper",numeric(f[2])}};
                else if(op=="ode")args={{"x0",numeric(f[1])},{"y0",numeric(f[2])},{"upper",numeric(f[3])}};
                else {
                    args={{"point",numeric(f[1])}};
                    if(op=="series")args["order"]=studio::parseInteger(to_string(f[2]),0,20);
                }
                request({{"op","tool"},{"name",op},{"source",to_string(f[0])},{"arguments",args}},false,
                    [this,op](Json const& result){showToolResult(op,result);});
            });
        }));
    }
    for(auto [title,op]:std::vector<std::pair<std::wstring,std::string>>{
        {L"行列式","det"},{L"逆矩阵","inverse"},{L"转置","transpose"},{L"秩","rank"},
        {L"简化行阶梯形","rref"},{L"零空间","nullspace"},{L"列空间","columnspace"},{L"行空间","rowspace"},
        {L"特征值与特征向量","eigen"},{L"奇异值分解","svd"},{L"伪逆","pseudoinverse"}}) {
        matrix.Items().Append(item(title,[this,op,title]{
            dialog(title,{{L"矩阵表达式",std::wstring(Source().Text())}},[this,op](auto const& fields) {
                request({{"op","tool"},{"name","matrix"},{"source",to_string(fields[0])},{"arguments",{{"op",op}}}},false,
                    [this](Json const& result){showToolResult("matrix",result);});
            });
        }));
    }
    for(auto [title,op]:std::vector<std::pair<std::wstring,std::string>>{{L"描述统计…","summary"},{L"单样本 t 检验…","ttest"},
        {L"双样本 t 检验…","twoSampleT"},{L"相关系数…","correlation"},{L"秩相关系数…","spearman"},
        {L"线性回归…","linear"},{L"多项式回归…","polynomial"}}) {
        dataMenu.Items().Append(item(title,[this,op,title] {
            tableDraft([this,op,title](studio::DraftSnapshot const& draft,Json const& table) {
                auto const& columns=table["columns"];
                std::wstring names;
                for(size_t index=0;index<columns.size() && index<8;++index) {
                    if(index)names+=L"   ";
                    names+=std::to_wstring(index+1)+L" "+label(columns[index]);
                }
                bool paired=op!="summary" && op!="ttest";
                std::vector<std::pair<std::wstring,std::wstring>> fields{{L"列号   "+names,L"1"}};
                if(paired) fields.emplace_back(L"第二列的列号",L"2");
                if(op=="ttest" || op=="twoSampleT")fields.emplace_back(L"原假设均值或均值差",L"0");
                if(op=="polynomial")fields.emplace_back(L"多项式次数（0–30）",L"2");
                dialog(title,fields,[this,paired,op,draft,count=columns.size()](auto const& f) {
                    if(!checkTableDraft(draft)) return;
                    auto limit=static_cast<int>(std::min<size_t>(count,10000));
                    Json indices=Json::array({studio::parseInteger(to_string(f[0]),1,limit)});
                    if(paired)indices.push_back(studio::parseInteger(to_string(f[1]),1,limit));
                    Json args={{"op",op}};
                    if(op=="ttest" || op=="twoSampleT")args["null"]=numeric(f.back());
                    if(op=="polynomial")args["degree"]=studio::parseInteger(to_string(f.back()),0,30);
                    std::string task=(op=="linear" || op=="polynomial")?"regression":"statistics";
                    afterDraft([this,task,args,indices](std::string const& id){
                        request({{"op","tool"},{"id",id},{"name",task},{"arguments",args},{"tableColumns",indices}},false,
                            [this,task](Json const& result){showToolResult(task,result);});
                    });
                });
            });
        }));
    }
    dataMenu.Items().Append(item(L"正态分布区间概率…",[this]{
        dialog(L"区间概率",{{L"均值 μ",L"0"},{L"标准差 σ",L"1"},{L"下界",L"-1"},{L"上界",L"1"}},[this](auto const& f){
            request({{"op","tool"},{"name","distribution"},{"arguments",{{"op","probability"},{"name","normal"},
                {"mean",numeric(f[0])},{"sd",numeric(f[1])},{"lower",numeric(f[2])},{"upper",numeric(f[3])}}}},false,
                [this](Json const& result){showToolResult("distribution",result);});
        });
    }));
    for(auto section:{algebra,calculus,matrix,dataMenu})Tools().Items().Append(section);
    addMenu(Tools(),L"单位换算…",[this]{
        dialog(L"单位换算",{{L"数值",L"1"},{L"原单位",L"m"},{L"目标单位",L"cm"}},[this](auto const& f){
            request({{"op","tool"},{"name","convert"},{"arguments",{{"value",numeric(f[0])},{"from",to_string(f[1])},{"to",to_string(f[2])}}}},false,
                [this](Json const& result){showToolResult("convert",result);});
        });
    });
}

void MainWindow::showToolResult(std::string const& name,Json const& result) {
    std::wstring title=L"计算结果",summary;
    if(name=="statistics")title=L"统计结果";
    if(name=="distribution")title=L"概率";
    if(name=="regression")title=L"回归";
    if(name=="convert")title=L"换算结果";
    if(name=="matrix")title=L"矩阵结果";
    if(name.starts_with("explain."))title=L"学习步骤";
    if(name=="ode")title=L"微分方程";
    if(name=="integrate")title=L"积分";
    if(name=="series")title=L"泰勒展开";
    if(name=="limit.analyze")title=L"极限分析";
    if(!result.is_object()) summary=label(result);
    auto property=[&](char const* key,wchar_t const* description){
        if(!member(result,key).is_null()) summary+=std::wstring(description)+L"    "+label(result[key])+L"\n";
    };
    if(result.contains("text")) summary+=label(result["text"])+L"\n";
    else if(result.contains("value") && !result["value"].is_object()) summary+=label(result["value"])+L" "+wide(text(result,"unit"))+L"\n";
    if(result.contains("expression")) summary+=label(result["expression"])+(result.contains("integrationConstant")?L" + C\n":L"\n");
    if(result.contains("solution")) summary+=solutionText(result["solution"]);
    else if(result.contains("roots"))summary+=solutionText(result);
    if(name.starts_with("explain.")) {
        int step=0;
        for(auto const& row:member(result,"steps")) {
            summary+=L"\n"+std::to_wstring(++step)+L"   "+wide(text(row,"explanationChinese"));
            if(text(state(),"mode")=="learning")summary+=L"\n"+wide(text(row,"explanationEnglish"));
            summary+=L"\n"+wide(text(row,"expression"))+L"   →   "+wide(text(row,"result"))+L"\n";
        }
    }
    for(auto [key,title]:std::vector<std::pair<char const*,wchar_t const*>>{
        {"count",L"样本量"},{"mean",L"均值"},{"median",L"中位数"},{"sum",L"总和"},{"minimum",L"最小值"},
        {"firstQuartile",L"第一四分位数"},{"thirdQuartile",L"第三四分位数"},{"maximum",L"最大值"},
        {"sampleStandardDeviation",L"样本标准差"},{"populationStandardDeviation",L"总体标准差"},
        {"sampleVariance",L"样本方差"},{"populationVariance",L"总体方差"},{"estimate",L"估计值"},
        {"nullValue",L"原假设值"},{"standardError",L"标准误"},{"statistic",L"检验统计量"},{"pValue",L"p 值"},
        {"degreesOfFreedom",L"自由度"},{"coefficients",L"系数（从常数项起）"},{"rSquared",L"R²"},
        {"sumSquaredErrors",L"残差平方和"},{"residualStandardError",L"残差标准误"},
        {"classification",L"分类"},{"isProven",L"已证明"},{"converged",L"收敛"},{"estimatedError",L"估计误差"},
        {"finalTime",L"终点"},{"finalState",L"终值"},{"success",L"成功"},{"acceptedSteps",L"接受步数"},
        {"eigenvalues",L"特征值"},{"eigenvectors",L"特征向量"},{"singularValues",L"奇异值"},
        {"maximumResidual",L"最大残差"},{"method",L"方法"}}) property(key,title);
    if(auto const& interval=member(result,"confidenceInterval");interval.is_object()) {
        summary+=wide(displayNumber(number(interval,"confidence")*100))+L"% 置信区间    ["+
            label(interval.at("lower"))+L", "+label(interval.at("upper"))+L"]\n";
    }
    for(auto key:{"notes","domainNotes","diagnostics"})for(auto const& note:member(result,key))
        if(note.is_string()) summary+=L"\n"+label(note);
    if(summary.empty()) summary=label(result);
    report(title,summary,true);
}
fire_and_forget MainWindow::report(std::wstring title,std::wstring explanation,bool allowNote) {
    auto lifetime=get_strong();
    try {
        ui::ContentDialog panel;
        panel.XamlRoot(Root().XamlRoot());panel.RequestedTheme(Root().ActualTheme());
        panel.Title(box_value(hstring(title)));panel.CloseButtonText(L"关闭");panel.SecondaryButtonText(L"复制");
        if(allowNote && !drafting)panel.PrimaryButtonText(L"加入笔记");
        ui::ScrollViewer view;view.MaxHeight(std::max(180.,Root().ActualHeight()*.59));
        ui::TextBlock content;
        content.Text(explanation);content.FontSize(15);content.TextWrapping(ux::TextWrapping::Wrap);
        content.IsTextSelectionEnabled(true);content.LineHeight(25);content.Margin({0,2,12,4});
        ux::Automation::AutomationProperties::SetAutomationId(content,L"MathReport");
        view.Content(content);panel.Content(view);
        auto choice=co_await panel.ShowAsync();
        if(!active)co_return;
        if(choice==ui::ContentDialogResult::Primary && allowNote) {
            request({{"op","add"},{"kind","note"},{"title",to_string(title)},{"source",to_string(explanation)}});
        } else if(choice==ui::ContentDialogResult::Secondary) {
            Windows::ApplicationModel::DataTransfer::DataPackage data;
            data.SetText(explanation);
            Windows::ApplicationModel::DataTransfer::Clipboard::SetContent(data);
            Windows::ApplicationModel::DataTransfer::Clipboard::Flush();
            status(L"已复制到剪贴板");
        }
    } catch(hresult_error const& e){if(active)error(std::wstring(e.message()));}
}
}
