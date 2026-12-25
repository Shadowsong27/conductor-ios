import Foundation

func conductorErrorMessage(for error: Error) -> String {
    if let apiError = error as? ConductorAPIError,
       case .server(_, let code, _) = apiError,
       let code
    {
        switch code {
        case "session_closed":
            return "This chat is closed."
        case "decision_answered":
            return "This decision is answered."
        case "turn_in_progress":
            return "Conductor is still answering. Try again when it finishes."
        default:
            break
        }
    }
    return AppSessionCore.message(for: error)
}
