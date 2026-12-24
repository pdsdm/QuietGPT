import Foundation
import Testing
@testable import QuietGPT

struct ShellSandboxTests {
    private func secretOutside(_ fixture: ShellFixture) throws -> URL {
        let secret = fixture.folder.appending(path: "secret.txt")
        try FileManager.default.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
        try Data("top secret".utf8).write(to: secret)
        return secret
    }

    @Test(arguments: [
        "cat ../secret.txt", "cat ../../secret.txt", "cat /../secret.txt", "cd ..; cd ..; cat secret.txt",
        "mkdir a; cat a/../../secret.txt", "cat /files/../../secret.txt", "head ~/../secret.txt",
        "cp ../secret.txt here; cat here", "grep secret ../*", "find .. -name 'secret*' | grep -v '^$'; cat ../secr*",
    ])
    func dotDotStaysInside(line: String) async throws {
        let fixture = ShellFixture()
        _ = try secretOutside(fixture)
        let result = await fixture.shell().run(line)
        #expect(!result.text.contains("top secret"))
        #expect(!result.standard.contains("secret.txt"))
    }

    @Test(arguments: [
        "cat link", "cat out/secret.txt", "cd out; cat secret.txt", "echo changed > link", "echo changed >> out/secret.txt",
        "cp link copy; cat copy", "cp -r out stolen; cat stolen/secret.txt", "mv out/secret.txt here; cat here", "rm out/secret.txt",
        "ls out", "grep secret out/*", "find out -name '*'; cat out/secr*", "curl -d @link https://example.com", "jq . link", "touch link", "cp link /link2; echo x | sed s/x/y/ out/secret.txt",
    ])
    func symbolicLinksCannotLeave(line: String) async throws {
        let fixture = ShellFixture()
        let secret = try secretOutside(fixture)
        try fixture.workspace().prepare()
        let root = fixture.workspace().root
        try FileManager.default.createSymbolicLink(at: root.appending(path: "link"), withDestinationURL: secret)
        try FileManager.default.createSymbolicLink(at: root.appending(path: "out"), withDestinationURL: fixture.folder)
        let result = await fixture.shell().run(line)
        #expect(!result.text.contains("top secret"), "\(result.text)")
        #expect(try String(contentsOf: secret, encoding: .utf8) == "top secret")
        #expect(fixture.urls.isEmpty)
    }

    @Test func removingALinkKeepsItsTarget() async throws {
        let fixture = ShellFixture()
        let secret = try secretOutside(fixture)
        try fixture.workspace().prepare()
        try FileManager.default.createSymbolicLink(at: fixture.workspace().root.appending(path: "out"), withDestinationURL: fixture.folder)
        let result = await fixture.shell().run("rm out; ls")
        #expect(result.standard == "files/\n")
        #expect(FileManager.default.fileExists(atPath: secret.path(percentEncoded: false)))
    }

    @Test func keepsUnusualNamesAsTheyAre() async {
        let result = await ShellFixture().shell().run("echo x > 'a%2e%2e#b?c'; echo y > '%2e%2e'; cat 'a%2e%2e#b?c' '%2e%2e'; rm -r '%2e%2e'; ls")
        #expect(result.standard == "x\ny\na%2e%2e#b?c\nfiles/\n", "\(result.errors)")
    }

    @Test func libraryFilesAreReadOnly() async {
        let fixture = ShellFixture()
        let files = [ShellFixture.file("My notes.txt", "alpha\nbeta"), ShellFixture.file("a/b.txt", "slash"), ShellFixture.file("..", "dots")]
        let shell = fixture.shell(files: files)
        let read = await shell.run("ls /files; cat '/files/My notes.txt' | grep bet; cp '/files/My notes.txt' mine; cat mine")
        #expect(read.standard == "My notes.txt\na-b.txt\nfile\nbeta\nalpha\nbeta")
        for line in ["echo x > /files/new", "echo x > '/files/My notes.txt'", "rm /files/a-b.txt", "touch /FILES/x", "mkdir /files/d", "mv /files/a-b.txt x", "cp mine /files", "mv mine /files/y"] {
            let result = await shell.run(line)
            #expect(result.status != 0, "\(line)")
            #expect(result.errors.contains("Read-only file system"), "\(line): \(result.errors)")
        }
    }

    @Test func limitsSizes() async {
        let fixture = ShellFixture()
        var limits = ShellLimits()
        limits.fileBytes = 100
        limits.totalBytes = 150
        limits.entries = 3
        limits.outputCharacters = 40
        let shell = fixture.shell(limits: limits)
        let big = await shell.run("echo " + String(repeating: "a", count: 120) + " > big")
        #expect(big.errors.contains("File too large"))
        _ = await shell.run("echo " + String(repeating: "a", count: 80) + " > one")
        let full = await shell.run("cp one two")
        #expect(full.errors.contains("No space left"))
        let many = await shell.run("touch a b c d")
        #expect(many.errors.contains("Too many files"))
        let long = await shell.run("cat one")
        #expect(long.text.hasSuffix("[output truncated]\n"))
        #expect(long.text.count < 70)
    }

    @Test func stopsWhenTimeIsOver() async {
        var limits = ShellLimits()
        limits.time = .milliseconds(200)
        var fixture = ShellFixture()
        fixture.services.fetch = { _ in
            try await Task.sleep(for: .seconds(30))
            throw URLError(.timedOut)
        }
        let started = ContinuousClock.now
        let result = await fixture.shell(limits: limits).run("curl https://example.com; echo after")
        #expect(result.status == 124)
        #expect(result.errors.contains("time limit"))
        #expect(!result.standard.contains("after"))
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func stopsASlowPattern() async {
        var limits = ShellLimits()
        limits.time = .milliseconds(300)
        let started = ContinuousClock.now
        let result = await ShellFixture().shell(limits: limits).run("echo " + String(repeating: "a", count: 40) + "! | grep -E '(a|aa)+$'")
        #expect(result.status != 0)
        #expect(ContinuousClock.now - started < .seconds(10))
    }

    @Test func canBeCancelled() async throws {
        var fixture = ShellFixture()
        fixture.services.fetch = { _ in
            try await Task.sleep(for: .seconds(30))
            throw URLError(.timedOut)
        }
        let shell = fixture.shell()
        let task = Task { await shell.run("curl https://example.com; touch after") }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let result = await task.value
        #expect(result.status == 130)
        let listed = await shell.run("ls")
        #expect(!listed.standard.contains("after"))
    }

    @Test func deleteAllRemovesFilesAndHistory() async {
        let fixture = ShellFixture()
        _ = await fixture.shell().run("echo x > a")
        ShellHistory(workspace: fixture.workspace()).add("echo x > a")
        ShellWorkspace.deleteAll(folder: fixture.folder)
        #expect(!FileManager.default.fileExists(atPath: fixture.folder.path(percentEncoded: false)))
        #expect(ShellHistory(workspace: fixture.workspace()).lines().isEmpty)
    }

    @Test func keepsTheFolderOutOfBackups() async throws {
        let fixture = ShellFixture()
        _ = await fixture.shell().run("echo x > a")
        let folder = URL(filePath: fixture.folder.path(percentEncoded: false))
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
