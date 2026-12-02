import IOKit.pwr_mgt

/// Owns the system assertion used while recording or processing.
/// Keeping its lifecycle in one object guarantees teardown releases it.
final class IdleSleepPreventer {
    private var assertionID: IOPMAssertionID = 0

    func acquire() {
        guard assertionID == 0 else { return }
        IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Scribe is recording or processing a meeting" as CFString,
            &assertionID
        )
    }

    func release() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    deinit { release() }
}
