import AppIntents

struct PauseRunIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pausar carrera"

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TRAZO_APP
        RunTracker.shared?.pause()
        #endif
        return .result()
    }
}

struct ResumeRunIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Reanudar carrera"

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TRAZO_APP
        RunTracker.shared?.resume()
        #endif
        return .result()
    }
}
