import Foundation

/// Why a file could not be read, restored or imported. In every case nothing has been changed.
public enum TransferError: LocalizedError, Equatable {
    case empty
    case unknownFile
    case unknownColumns
    case damaged
    case unclosedQuote(line: Int)
    /// `app` is a product name, so it is not translated.
    case newerVersion(app: String)
    case workoutInProgress
    /// A recent workout in progress that this device did not start. Sync brought it.
    case workoutOnAnotherDevice
    case safetyCopyFailed
    case planTooLarge
    case newerPlan
    /// A mistake in a plan written as YAML, which people edit by hand.
    case unreadablePlanLine(Int)

    public var errorDescription: String? {
        switch self {
        case .empty:
            String(localized: "This file is empty.", bundle: .module)
        case .unknownFile:
            String(localized: "Chalk can’t read this kind of file. Choose a Chalk or Iron backup, or a CSV file from Strong, Hevy or Fitbod.", bundle: .module)
        case .unknownColumns:
            String(localized: "The columns in this file don’t match an export from Strong, Hevy or Fitbod. Export it again in English, without editing it.", bundle: .module)
        case .damaged:
            String(localized: "This file is damaged or incomplete, so nothing was changed. Try another copy.", bundle: .module)
        case .unclosedQuote(let line):
            String(localized: "This file is damaged: a quoted text starting on line \(line) never ends. Nothing was changed.", bundle: .module)
        case .newerVersion(let app):
            String(localized: "This backup comes from a newer version of \(app), which this version of Chalk can’t read. Update Chalk and try again.", bundle: .module)
        case .workoutInProgress:
            String(localized: "Finish or discard your current workout before replacing your data.", bundle: .module)
        case .workoutOnAnotherDevice:
            String(localized: "A workout is in progress on another device. Finish or discard it there, then try again once it has synced. You can also replace your data a day after that workout started.", bundle: .module)
        case .safetyCopyFailed:
            String(localized: "Chalk couldn’t save a copy of your current data first, so nothing was replaced.", bundle: .module)
        case .planTooLarge:
            String(localized: "This plan is too big for a plan file.", bundle: .module)
        case .newerPlan:
            String(localized: "This plan comes from a newer version of Chalk. Update Chalk and try again.", bundle: .module)
        case .unreadablePlanLine(let line):
            String(localized: "Line \(line) of this plan can’t be read. Check its spacing, colons and quotation marks. Nothing was changed.", bundle: .module)
        }
    }
}
