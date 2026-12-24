import Testing

@MainActor
struct ContextEvaluatorTests {
    @Test func noDestinationsRequireNoSorting() {
        let context = OrgContext(name: "Empty")
        #expect(ContextEvaluator().isSatisfied(assetID: "photo", in: context))
    }

    @Test func onlyDestinationMembershipCounts() {
        let context = OrgContext(name: "Travel", sourceKind: .album, sourceAlbumLocalID: "inbox")
        context.albumLocalIDs = ["places", "people"]
        context.pinnedAlbumLocalIDs = ["favorites"]

        // Populate every album through the live cache API before querying membership.
        let evaluator = ContextEvaluator()
        evaluator.noteAdded(asset: "photo", to: "inbox")
        evaluator.noteAdded(asset: "photo", to: "favorites")
        evaluator.noteAdded(asset: "other", to: "places")
        evaluator.noteAdded(asset: "other", to: "people")
        #expect(!evaluator.isSatisfied(assetID: "photo", in: context))

        evaluator.noteAdded(asset: "photo", to: "people")
        #expect(evaluator.isSatisfied(assetID: "photo", in: context))
        evaluator.noteAdded(asset: "photo", to: "places")
        evaluator.noteRemoved(asset: "photo", from: "people")
        #expect(evaluator.isSatisfied(assetID: "photo", in: context))
        evaluator.noteRemoved(asset: "photo", from: "places")
        #expect(!evaluator.isSatisfied(assetID: "photo", in: context))
        #expect(evaluator.isSatisfied(assetID: "other", in: context))
    }
}
