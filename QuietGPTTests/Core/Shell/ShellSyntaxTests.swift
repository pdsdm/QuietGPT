import Foundation
import Testing
@testable import QuietGPT

struct ShellSyntaxTests {
    private func output(_ line: String) async -> ShellOutput {
        await ShellFixture().shell().run(line)
    }

    @Test(arguments: [
        ("echo a   b", "a b\n"),
        ("echo 'a   b' \"c  d\"", "a   b c  d\n"),
        ("echo a\\ \\ b \\$X", "a  b $X\n"),
        ("echo 'it''s' \"say \\\"hi\\\"\"", "its say \"hi\"\n"),
        ("echo '$HOME | ; > &&'", "$HOME | ; > &&\n"),
        ("echo \"\" x", " x\n"),
        ("echo a # comment", "a\n"),
        ("echo a#b $", "a#b $\n"),
        ("X=1; echo $X ${X}2 \"$X\" '$X'", "1 12 1 $X\n"),
        ("X='a  b'; echo $X; echo \"$X\"", "a b\na  b\n"),
        ("echo [$NOTHING]", "[]\n"),
        ("echo hello | tr a-z A-Z | cut -c 1-4", "HELL\n"),
        ("false_command; echo $?", "127\n"),
        ("echo a && echo b || echo c", "a\nb\n"),
        ("cat missing && echo b || echo c", "c\n"),
        ("echo a\necho b", "a\nb\n"),
        ("echo a |\n cat &&\n echo b;", "a\nb\n"),
        ("echo -n a", "a"),
    ])
    func runsLines(line: String, expected: String) async {
        let result = await output(line)
        #expect(result.standard == expected)
    }

    @Test(arguments: [
        ("echo $(date)", "command substitution"),
        ("echo \"$(date)\"", "command substitution"),
        ("echo `date`", "command substitution"),
        ("for x in a; do echo $x; done", "loops are not supported"),
        ("while true; do echo; done", "loops are not supported"),
        ("if true; then echo; fi", "if blocks are not supported"),
        ("sleep 1 &", "background jobs"),
        ("cat < a", "input redirection"),
        ("ls 2>/dev/null", "2> is not supported"),
        ("(ls)", "subshells"),
        ("echo 'a", "unterminated single quote"),
        ("echo \"a", "unterminated double quote"),
        ("| ls", "unexpected |"),
        ("ls &&", "a command is missing"),
        ("echo >", "file name is missing"),
        ("ls ;; ls", "unexpected ;"),
    ])
    func rejectsUnsupportedSyntaxWithoutRunningAnything(line: String, message: String) async {
        let fixture = ShellFixture()
        let result = await fixture.shell().run("touch made; " + line)
        #expect(result.status == 2)
        #expect(result.errors.contains(message), "\(result.errors)")
        let listed = await fixture.shell().run("ls")
        #expect(listed.standard == "files/\n")
    }

    @Test func reportsUnknownCommands() async {
        let result = await output("foo bar")
        #expect(result.errors == "foo: command not found\n")
        #expect(result.status == 127)
    }

    @Test func redirectsAndKeepsState() async {
        let fixture = ShellFixture()
        let shell = fixture.shell()
        _ = await shell.run("mkdir -p a/b; cd a; echo one > b/f; echo two >> b/f; X=kept")
        let result = await shell.run("pwd; cat b/f; echo $X $PWD; echo gone > /dev/null")
        #expect(result.standard == "/a\none\ntwo\nkept /a\n")
    }

    @Test func pipelineDoesNotMoveTheShell() async {
        let result = await output("mkdir a; cd a | cat; pwd")
        #expect(result.standard == "/\n")
    }

    @Test func expandsGlobsUnlessQuoted() async {
        let result = await output("touch a.txt b.txt c.md .hidden.txt; echo *.txt; echo '*.txt' \"*.md\"; echo *.zip; P='*.md'; echo $P \"$P\"")
        #expect(result.standard == "a.txt b.txt\n*.txt *.md\n*.zip\nc.md *.md\n")
    }

    @Test func limitsGrowingVariables() async {
        let line = "X=aaaaaaaaaa;" + String(repeating: "X=$X$X$X$X;", count: 12) + "echo done"
        let result = await output(line)
        #expect(result.errors.contains("variable too large"))
    }

    @Test func rejectsAVeryLongLine() async {
        let result = await output("echo " + String(repeating: "a", count: 5_000))
        #expect(result.status == 2)
    }
}
