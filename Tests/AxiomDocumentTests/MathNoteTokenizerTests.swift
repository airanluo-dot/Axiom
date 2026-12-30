import Foundation
import Testing
import AxiomDocument

@Test func mathNoteTokensRoundtripUnicodeEscapesAndUnfinishedInput() {
    let cases = [
        "周长 $2*pi*r$，动态值 {{r}}；面积 $$pi*r^2$$。",
        "😀 微积分 $sqrt(x^2+1)$ 的结果是 {{1/3}}",
        #"金额 \$5，未完成公式 $x+"#,
        "前文\n$$matrix([[1,2],[3,4]])$$\n后文",
        "普通 Markdown **粗体** 与 (x,y)",
        "`$x$` 与 ```\n{{a}}\n```，可显示 $x^2$",
        "~~~\n$$x^2$$\n~~~\n文字 {{a}}"
    ]
    for source in cases {
        let tokens = MathNoteTokenizer.tokens(in: source)
        #expect(tokens.map(\.original).joined() == source)
        for token in tokens {
            #expect((source as NSString).substring(with: token.range) == token.original)
            if let kind = token.kind { #expect(kind.encode(token.expression) == token.original) }
        }
    }
    #expect(MathNoteTokenizer.tokens(in: #"金额 \$5"#).allSatisfy { $0.kind == nil })
    #expect(MathNoteTokenizer.tokens(in: "`$x$` 与 ```\n{{a}}\n```").allSatisfy { $0.kind == nil })
    #expect(MathNoteTokenizer.tokens(in: "~~~\n$$x$$\n~~~").allSatisfy { $0.kind == nil })
    #expect(MathNoteTokenizer.tokens(in: "$跨\n行$").allSatisfy { $0.kind == nil })
    #expect(MathNoteTokenizer.tokens(in: "$$跨\n行$$").first?.kind == .displayedFormula)
}
