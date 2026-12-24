import Foundation
import Testing
@testable import QuietGPT

struct ShellCommandTests {
    private func run(_ lines: String...) async -> ShellOutput {
        let shell = ShellFixture().shell()
        var output = ShellOutput()
        for line in lines { output = await shell.run(line) }
        return output
    }

    private let fruit = "echo 'pear 3' > f; echo 'Apple 10' >> f; echo 'fig 2' >> f; echo 'fig 2' >> f"

    @Test(arguments: [
        ("cat f", "pear 3\nApple 10\nfig 2\nfig 2\n"),
        ("cat -n f | head -1", "1\tpear 3\n"),
        ("head -n 2 f", "pear 3\nApple 10\n"),
        ("tail -1 f", "fig 2\n"),
        ("tail -n +3 f", "fig 2\nfig 2\n"),
        ("grep -i apple f", "Apple 10\n"),
        ("grep -v fig f", "pear 3\nApple 10\n"),
        ("grep -n fig f", "3:fig 2\n4:fig 2\n"),
        ("grep -c fig f", "2\n"),
        ("grep -E '^(pear|fig) [0-9]+$' f | wc -l", "3\n"),
        ("grep 'pear\\|Apple' f", "pear 3\nApple 10\n"),
        ("grep '(' f || echo none", "none\n"),
        ("sort f", "Apple 10\nfig 2\nfig 2\npear 3\n"),
        ("sort -u -r f", "pear 3\nfig 2\nApple 10\n"),
        ("cut -d ' ' -f 2 f | sort -n", "2\n2\n3\n10\n"),
        ("cut -d ' ' -f 2 f | sort -n -r | head -1", "10\n"),
        ("uniq -c f", "   1 pear 3\n   1 Apple 10\n   2 fig 2\n"),
        ("wc f", "4 8 28 f\n"),
        ("wc -c -l f", "4 28 f\n"),
        ("cut -c 1-3 f | head -2", "pea\nApp\n"),
        ("cat f | tr -d 'a-z ' | head -2", "3\nA10\n"),
        ("echo ABC | tr '[:upper:]' '[:lower:]'", "abc\n"),
        ("sed 's/g/G/g' f | tail -1", "fiG 2\n"),
        ("echo aaa | sed s/a/b/", "baa\n"),
        ("echo a.b/c | sed 's|\\.b/|[&] |'", "a[.b/] c\n"),
        ("echo 'key: 42' | sed 's/\\([a-z]*\\): \\([0-9]*\\)/\\2=\\1/'", "42=key\n"),
        ("echo 'cost $1' | sed 's/cost/$0/'", "$0 $1\n"),
    ])
    func processesText(line: String, expected: String) async {
        let result = await run(fruit, line)
        #expect(result.standard == expected, "\(result.errors)")
    }

    @Test(arguments: [
        ("grep", "missing pattern"),
        ("grep '[' f", "invalid pattern"),
        ("sed p f", "only s/old/new/"),
        ("sed -i s/a/b/ f", "invalid option"),
        ("sed 's/a/b/p' f", "only s/old/new/"),
        ("ls -R", "invalid option"),
        ("cut f", "use -f or -c"),
        ("find . -delete", "not supported"),
        ("cat nothing", "cat: nothing: No such file or directory"),
        ("cd f", "cd: f: Not a directory"),
        ("rm", "missing operand"),
        ("calc 2+", "not a sum"),
    ])
    func explainsErrors(line: String, message: String) async {
        let result = await run("touch f", line)
        #expect(result.status != 0)
        #expect(result.errors.contains(message), "\(result.errors)")
    }

    @Test func changesFiles() async {
        let result = await run(
            "mkdir -p docs/old; echo hi > docs/a.txt; cp docs/a.txt docs/b.txt; mv docs/b.txt docs/old; cp -r docs copy; rm docs/a.txt",
            "find . -name '*.txt'; find docs -type d"
        )
        #expect(result.standard == "./copy/a.txt\n./copy/old/b.txt\n./docs/old/b.txt\ndocs\ndocs/old\n")
    }

    @Test func guardsDestructiveMistakes() async {
        let result = await run("mkdir d; echo x > d/a", "rm d; cp d e; mv d d/inside; cp -r d d/inside; rm -r /; rm -r /files; rm -rf nothing", "ls d")
        #expect(result.standard == "a\n")
        let kept = await run("mkdir d; echo keep > f", "mv d f", "cat f")
        #expect(kept.standard == "keep\n")
        let errors = await run("mkdir d", "rm d; cp d e; mv d d/inside; cp -r d d/inside; rm -r /; rm -r /files")
        #expect(errors.errors.contains("rm: d: Is a directory"))
        #expect(errors.errors.contains("into itself"))
        #expect(errors.errors.contains("Cannot remove the root folder"))
        #expect(errors.errors.contains("Read-only file system"))
    }

    @Test func listsAndShowsHelp() async {
        let listed = await run("echo abc > b; mkdir a; touch .hidden", "ls; ls -a; ls -l b")
        #expect(listed.standard.hasPrefix("a/\nb\nfiles/\n.hidden\n"))
        #expect(listed.standard.contains("-       4 "))
        for name in ShellCatalog.names {
            let help = await run("\(name) --help")
            #expect(help.standard.hasPrefix("usage: \(name)"), "\(name)")
            #expect(help.status == 0)
        }
        let overview = await run("help")
        #expect(ShellCatalog.names.allSatisfy { overview.standard.contains($0) })
    }

    @Test func printsDatesAndSums() async {
        let result = await run("date -u '+%Y-%m-%d %H:%M %s'; calc '(64.5*18)/100'; calc 2 + 3")
        #expect(result.standard == "2027-01-15 08:00 1800000000\n11.61\n5\n")
    }

    @Test func clearsTheScreenAndListsHistory() async {
        let fixture = ShellFixture()
        let shell = fixture.shell()
        ShellHistory(workspace: fixture.workspace()).add("ls")
        ShellHistory(workspace: fixture.workspace()).add("pwd")
        let listed = await shell.run("history")
        #expect(listed.standard == "1  ls\n2  pwd\n")
        let cleared = await shell.run("echo a; clear")
        #expect(cleared.clears && cleared.pieces.isEmpty)
        _ = await shell.run("history -c")
        #expect(ShellHistory(workspace: fixture.workspace()).lines().isEmpty)
    }

    private let json = #"echo '{"a":{"b":[1,2.5,true,null,"x"]},"z":1.1}' > j"#

    @Test(arguments: [
        ("jq -c . j", "{\"a\":{\"b\":[1,2.5,true,null,\"x\"]},\"z\":1.1}\n"),
        ("jq .z j", "1.1\n"),
        ("jq '.a.b[0]' j", "1\n"),
        ("jq '.a.b[-1]' j", "\"x\"\n"),
        ("jq -r '.a.b[4]' j", "x\n"),
        ("jq '.a.b[]' j", "1\n2.5\ntrue\nnull\n\"x\"\n"),
        ("jq -c 'keys' j", "[\"a\",\"z\"]\n"),
        ("jq '.a.b | length' j", "5\n"),
        ("jq '.[\"a\"] | keys | .[0]' j", "\"b\"\n"),
        ("jq '.a.missing' j", "null\n"),
        ("cat j | jq .a", "{\n  \"b\": [\n    1,\n    2.5,\n    true,\n    null,\n    \"x\"\n  ]\n}\n"),
    ])
    func readsJSON(line: String, expected: String) async {
        let result = await run(json, line)
        #expect(result.standard == expected, "\(result.errors)")
    }

    @Test(arguments: ["jq 'map(.)' j", "jq .z.b j", "jq '.z[]' j", "echo nope | jq ."])
    func rejectsBadJSONRequests(line: String) async {
        let result = await run(json, line)
        #expect(result.status != 0)
        #expect(result.errors.hasPrefix("jq: "))
    }
}
