import Foundation
import TicklessCore
import TicklessMCP

// The Tickless MCP server. An AI assistant starts this program and talks to it over standard
// input and output, one JSON-RPC message per line. It opens no network connection.
//
//   claude mcp add tickless -- /Applications/Tickless.app/Contents/MacOS/tickless-mcp

if CommandLine.arguments.contains("--version") {
    print("tickless-mcp \(MCPServer.serverVersion)")
    exit(0)
}
if CommandLine.arguments.contains("--help") {
    print("""
    tickless-mcp \(MCPServer.serverVersion)
    A Model Context Protocol server for Tickless. It is meant to be started by an AI assistant,
    not by hand. Turn it on in Tickless under Privacy & Settings, then add it to your assistant:

      claude mcp add tickless -- \(CommandLine.arguments[0])

    TICKLESS_DB=/path/to/file.sqlite points it at another database.
    """)
    exit(0)
}

// Never create the database here: an empty file would look like a first run to the app.
let url = DataStore.defaultURL
let store = FileManager.default.fileExists(atPath: url.path) ? try? DataStore(path: url.path) : nil

let server = MCPServer(store: store, onWrite: {
    // The app listens for this and reloads, so a new entry shows up without a restart.
    DistributedNotificationCenter.default().postNotificationName(
        MCPSettings.dataChanged, object: nil, userInfo: nil, deliverImmediately: true)
})

while let line = readLine(strippingNewline: true) {
    guard let reply = server.handle(line: line) else { continue }
    FileHandle.standardOutput.write(Data((reply + "\n").utf8))
}
