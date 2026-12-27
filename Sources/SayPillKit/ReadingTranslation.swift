/// What happens with the passage that is being read. The pill shows it with the same key and the same row of languages as a dictation.
struct ReadingTranslation: Equatable, Sendable {
    /// The language of the text, and the one the person has chosen. Nil if they haven't, or if the text is in it already.
    let from: String, to: String?
    /// False if it is read in the original.
    var isOn = true
    /// The voices speak the original too, so there is something to change to.
    let canStop: Bool
}
