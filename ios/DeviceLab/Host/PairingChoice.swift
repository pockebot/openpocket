/// Only two app-owned vaults. Never discard a record or silently choose
/// between pending/committed or competing targets.
enum PairingChoice: Equatable {
    case original, comparison, blocked

    static func select(original: Int, comparison: Int, requestComparison: Bool) -> Self {
        switch (original, comparison) {
        case (0, 0): return requestComparison ? .comparison : .original
        case (1, 0) where !requestComparison: return .original
        case (0, 1) where !requestComparison: return .comparison
        default: return .blocked
        }
    }
}
