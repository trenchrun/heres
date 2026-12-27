/// Whether a condition comes true within 30 seconds, checked every 50 milliseconds.
func eventually(isolation: isolated (any Actor)? = #isolation, _ condition: () throws -> Bool) async rethrows -> Bool {
    let deadline = ContinuousClock.now + .seconds(30)
    while ContinuousClock.now < deadline {
        if try condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return try condition()
}
