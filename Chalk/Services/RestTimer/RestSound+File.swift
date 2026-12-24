import ChalkCore

extension RestSound {
    var fileName: String {
        switch self {
        case .chime: "RestOver.wav"
        case .knock: "RestKnock.wav"
        }
    }
}
