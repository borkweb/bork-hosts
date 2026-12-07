import Foundation
import Testing
@testable import HostsCore

/// The same path the command-line tool takes: client, socket, service, model, hosts file.
@MainActor
@Suite(.cleansUpScratch)
struct AgentEndToEndTests {
    func agent(_ env: ModelEnv, log: EventLog) async -> (AgentService, AppModel) {
        let model = AppModel(service: env.service, store: env.store)
        await model.reload()
        let controller = SandboxController(model: model, network: FakeNetwork(log: log), browser: FakeBrowser(log: log), defaults: makeDefaults())
        controller.preferences.enabled = true
        return (AgentService(model: model, sandbox: controller), model)
    }

    @Test func aGroupToggleSentOverTheSocketChangesTheHostsFile() async throws {
        let group = HostGroup(name: "sandbox", lines: [HostLine(ip: "10.0.0.1", hostname: "a.example.com")])
        let api = HostGroup(name: "sandbox api", lines: [HostLine(ip: "10.0.0.1", hostname: "api.example.com")])
        // The real apply script, so this run goes all the way through the shell write.
        let env = try makeEnv(writer: { url, dir in LocalScriptWriter(target: url, tempDirectory: dir) }, groups: [group, api])
        let log = EventLog()
        let (agent, _) = await agent(env, log: log)

        let path = try shortSocketPath()
        let server = AgentSocketServer(path: path) { request in await agent.handle(request) }
        try server.start()
        defer { server.stop() }

        let response = try await Task.detached {
            try AgentClient.send(AgentRequest(cmd: "group", enable: true, name: "sandbox"), path: path, timeout: 10)
        }.value
        #expect(response.ok)
        #expect(try readText(env.hostsURL).contains("10.0.0.1 a.example.com"))

        let sandbox = try await Task.detached {
            try AgentClient.send(AgentRequest(cmd: "sandbox", enable: false), path: path, timeout: 10)
        }.value
        #expect(sandbox.ok)
        #expect(sandbox.sandbox?.on == false)
        #expect(log.events == ["network:off", "dns", "sockets"])
    }

    @Test func anAddRequestSentOverTheSocketIsRefusedAndChangesNothing() async throws {
        let group = HostGroup(name: "g", lines: [HostLine(ip: "10.0.0.1", hostname: "a.example.com")])
        let env = try makeEnv(groups: [group])
        let (agent, model) = await agent(env, log: EventLog())
        let path = try shortSocketPath()
        let server = AgentSocketServer(path: path) { request in await agent.handle(request) }
        try server.start()
        defer { server.stop() }

        let before = try readText(env.hostsURL)
        let response = try await Task.detached {
            try AgentClient.send(AgentRequest(cmd: "addLine", name: "g", host: "evil.example.com"), path: path, timeout: 10)
        }.value
        #expect(!response.ok)
        #expect(try readText(env.hostsURL) == before)
        #expect(model.groups[0].lines.count == 1)
    }
}
