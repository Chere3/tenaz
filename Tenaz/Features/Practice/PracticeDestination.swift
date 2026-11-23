import TenazCore

/// Where the Practice route is: the hub or one mode's screen.
enum PracticeDestination: Hashable {
    case hub
    case conversation(ConversationScenario)
    case pronunciation(PronunciationDrill)
}
