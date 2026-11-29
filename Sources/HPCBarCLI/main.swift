import Foundation
import HPCBarCore

// The `hpcbar` command. Everything it does is in `CommandLineTool`, where it is tested.
let result = CommandLineTool.run(Array(CommandLine.arguments.dropFirst()))
if !result.output.isEmpty { print(result.output) }
if !result.error.isEmpty { FileHandle.standardError.write(Data((result.error + "\n").utf8)) }
exit(result.exitCode)
