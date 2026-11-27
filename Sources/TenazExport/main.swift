import Foundation
import TenazCore

// A thin shell: the command lives in TenazCore (DiegoOSExportCommand), where it is tested.
exit(DiegoOSExportCommand.main(CommandLine.arguments, environment: .current()))
