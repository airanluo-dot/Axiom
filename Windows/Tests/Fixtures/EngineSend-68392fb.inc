// Verbatim Engine::send from 68392fb9e619c49550d0fcc84bab7cf10560dfd7.
// Included only inside the baseline test namespace; never shipped in Axiom.
Json Engine::send(Json const& value) {
    std::string line = value.dump() + '\n';
    size_t offset = 0;
    while (offset < line.size()) {
        DWORD n = 0;
        check_bool(WriteFile(writeEnd.get(), line.data() + offset, static_cast<DWORD>(std::min<size_t>(65536, line.size()-offset)), &n, nullptr));
        if (!n) throw hresult_error(E_FAIL, L"计算进程写入失败");
        offset += n;
    }
    std::array<char, 65536> block;
    size_t begin = 0;
    for (;;) {
        auto end = remainder.find('\n',begin);
        if (end != std::string::npos) {
            auto result = Json::parse(remainder.begin(), remainder.begin() + end);
            remainder.erase(0,end+1);
            return result;
        }
        begin = remainder.size();
        DWORD n = 0;
        if (!ReadFile(readEnd.get(),block.data(),static_cast<DWORD>(block.size()),&n,nullptr) || !n) {
            DWORD code = 0;
            GetExitCodeProcess(child.get(),&code);
            diagnose("Studio stream closed: "+std::to_string(code));
            throw hresult_error(E_FAIL,L"计算进程已关闭，请在新窗口中重新打开文档。");
        }
        remainder.append(block.data(),n);
    }
}
