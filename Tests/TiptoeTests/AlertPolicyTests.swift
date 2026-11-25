import Testing

@testable import Tiptoe

struct AlertPolicyTests {
    @Test func anUpdateTiptoeHoldsIsNeverShown() {
        #expect(AlertPolicy.decide(heldByTiptoe: true, critical: false, alreadyShown: false) == .waits)
        #expect(AlertPolicy.decide(heldByTiptoe: true, critical: true, alreadyShown: false) == .waits)
    }

    @Test func aCriticalUpdateIsSparklesToShow() {
        #expect(AlertPolicy.decide(heldByTiptoe: false, critical: true, alreadyShown: true) == .sparkleShows)
    }

    @Test func anUpdateThatNeedsThePersonIsShownOnceAtAQuietMoment() {
        #expect(AlertPolicy.decide(heldByTiptoe: false, critical: false, alreadyShown: false) == .atQuietMoment)
        #expect(AlertPolicy.decide(heldByTiptoe: false, critical: false, alreadyShown: true) == .waits)
    }
}
