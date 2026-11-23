/// One line in a hub section.
struct PracticeEntry: Identifiable {
    let id: String
    let title: String
    let blurb: String
    let action: () -> Void
}
